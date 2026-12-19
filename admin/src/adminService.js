import {
  Timestamp,
  collection,
  doc,
  runTransaction,
  serverTimestamp,
} from 'firebase/firestore';
import { isValidAlgerianPhone } from './adminValidation.js';

const allowedTransitions = {
  waiting: ['called', 'cancelled', 'skipped'],
  called: ['serving', 'cancelled', 'skipped'],
  serving: ['completed'],
};
const terminalStatuses = new Set(['completed', 'cancelled', 'skipped']);

function requireText(value, label, min = 1, max = 100) {
  const text = String(value ?? '').trim();
  if (text.length < min || text.length > max) {
    throw new Error(`قيمة ${label} غير صالحة.`);
  }
  return text;
}
function dateFromMillis(value) {
  return value === null || value === undefined ? null : Timestamp.fromMillis(Number(value));
}
function auditRef(db) {
  return doc(collection(db, 'adminAuditLogs'));
}
function writeAudit(tx, ref, actorUid, action, targetType, targetId, before, after) {
  tx.set(ref, {
    action,
    targetType,
    targetId,
    actorUid,
    createdAt: serverTimestamp(),
    before,
    after,
  });
}

async function updateShop({ db, actorUid, payload }) {
  const shopId = requireText(payload.shopId, 'معرّف المحل', 1, 160);
  const ref = doc(db, 'shops', shopId);
  const logRef = auditRef(db);
  await runTransaction(db, async (tx) => {
    const snapshot = await tx.get(ref);
    if (!snapshot.exists()) throw new Error('المحل غير موجود.');
    const beforeData = snapshot.data();
    const changes = {};
    if (payload.name !== undefined) changes.name = requireText(payload.name, 'اسم المحل', 2, 100);
    if (payload.city !== undefined) changes.city = requireText(payload.city, 'المدينة', 2, 100);
    if (payload.phone !== undefined) changes.phone = requireText(payload.phone, 'الهاتف', 0, 24);
    if (payload.status !== undefined) {
      if (!['open', 'closed'].includes(payload.status)) throw new Error('حالة المحل غير مدعومة.');
      changes.status = payload.status;
    }
    if (payload.averageServiceMinutes !== undefined) {
      const minutes = Number(payload.averageServiceMinutes);
      if (!Number.isInteger(minutes) || minutes < 5 || minutes > 120) {
        throw new Error('متوسط مدة الخدمة يجب أن يكون بين 5 و120 دقيقة.');
      }
      changes.averageServiceMinutes = minutes;
    }
    if (!Object.keys(changes).length) throw new Error('لا توجد تغييرات لحفظها.');
    const before = Object.fromEntries(Object.keys(changes).map((key) => [key, beforeData[key] ?? null]));
    tx.update(ref, { ...changes, updatedAt: serverTimestamp(), updatedBy: actorUid });
    writeAudit(tx, logRef, actorUid, 'shop.update', 'shop', shopId, before, changes);
  });
}

async function updateAccount({ db, actorUid, payload, suspended }) {
  const uid = requireText(payload.uid, 'معرّف الحساب', 1, 160);
  if (uid === actorUid) throw new Error('لا يمكن تعليق حساب المالك أو تعديل حالته من هذه الصفحة.');
  const ref = doc(db, 'profiles', uid);
  const logRef = auditRef(db);
  await runTransaction(db, async (tx) => {
    const snapshot = await tx.get(ref);
    if (!snapshot.exists()) throw new Error('ملف الحساب غير موجود.');
    const beforeData = snapshot.data();
    const changes = suspended === undefined
      ? {
          displayName: requireText(payload.displayName, 'الاسم', 2, 80),
          phoneNumber: requireText(payload.phoneNumber, 'الهاتف', 13, 13),
        }
      : { platformStatus: suspended ? 'suspended' : 'active' };
    if (changes.phoneNumber && !isValidAlgerianPhone(changes.phoneNumber)) {
      throw new Error('رقم الهاتف يجب أن يكون بصيغة +213XXXXXXXXX.');
    }
    const before = Object.fromEntries(Object.keys(changes).map((key) => [key, beforeData[key] ?? null]));
    tx.update(ref, { ...changes, updatedAt: serverTimestamp() });
    const action = suspended === undefined
      ? 'account.profile.update'
      : suspended ? 'account.suspend' : 'account.reactivate';
    writeAudit(tx, logRef, actorUid, action, 'account', uid, before, changes);
  });
}

async function updateSubscription({ db, actorUid, payload }) {
  const shopId = requireText(payload.shopId, 'معرّف المحل', 1, 160);
  if (!['free', 'monthly', 'yearly'].includes(payload.plan)) throw new Error('الخطة غير صالحة.');
  if (!['trial', 'active', 'expired', 'cancelled'].includes(payload.status)) {
    throw new Error('حالة الاشتراك غير صالحة.');
  }
  if (payload.status === 'trial'
      && (!Number.isFinite(Number(payload.trialEndsAtMillis))
        || Number(payload.trialEndsAtMillis) <= Date.now())) {
    throw new Error('تاريخ نهاية التجربة يجب أن يكون في المستقبل.');
  }
  if (payload.status === 'active' && payload.plan === 'free') {
    throw new Error('اختر الخطة الشهرية أو السنوية لتفعيل الاشتراك.');
  }
  if (payload.status === 'active'
      && (!Number.isFinite(Number(payload.subscriptionEndsAtMillis))
        || Number(payload.subscriptionEndsAtMillis) <= Date.now())) {
    throw new Error('تاريخ نهاية الاشتراك يجب أن يكون في المستقبل.');
  }
  const changes = {
    plan: payload.plan,
    subscriptionStatus: payload.status,
    trialEndsAt: dateFromMillis(payload.trialEndsAtMillis),
    subscriptionEndsAt: dateFromMillis(payload.subscriptionEndsAtMillis),
  };
  const ref = doc(db, 'shops', shopId);
  const logRef = auditRef(db);
  await runTransaction(db, async (tx) => {
    const snapshot = await tx.get(ref);
    if (!snapshot.exists()) throw new Error('المحل غير موجود.');
    const data = snapshot.data();
    const before = Object.fromEntries(Object.keys(changes).map((key) => [key, data[key] ?? null]));
    tx.update(ref, { ...changes, updatedAt: serverTimestamp(), updatedBy: actorUid });
    const after = {
      plan: changes.plan,
      subscriptionStatus: changes.subscriptionStatus,
      trialEndsAtMillis: changes.trialEndsAt?.toMillis() ?? null,
      subscriptionEndsAtMillis: changes.subscriptionEndsAt?.toMillis() ?? null,
    };
    writeAudit(tx, logRef, actorUid, 'subscription.update', 'shop', shopId, before, after);
  });
}


async function archiveShop({ db, actorUid, payload, archived }) {
  const shopId = requireText(payload.shopId, 'معرّف المحل', 1, 160);
  const ref = doc(db, 'shops', shopId);
  const queueRef = doc(db, 'shops', shopId, 'meta', 'queue');
  const logRef = auditRef(db);
  await runTransaction(db, async (tx) => {
    const snapshot = await tx.get(ref);
    if (!snapshot.exists()) throw new Error('المحل غير موجود.');
    const queueSnapshot = await tx.get(queueRef);
    const beforeData = snapshot.data();
    if (archived && Number(queueSnapshot.data()?.activeCount || 0) > 0) {
      throw new Error('لا يمكن حذف المحل الآن لوجود حجوزات نشطة. أنهِ الطابور أولاً.');
    }
    const changes = archived
      ? { platformStatus: 'deleted', status: 'closed' }
      : { platformStatus: 'active', status: 'closed' };
    tx.update(ref, { ...changes, updatedAt: serverTimestamp(), updatedBy: actorUid });
    writeAudit(tx, logRef, actorUid, archived ? 'shop.archive' : 'shop.restore',
      'shop', shopId,
      { platformStatus: beforeData.platformStatus || 'active', status: beforeData.status || 'closed' },
      changes);
  });
}

async function setAccountDeleted({ db, actorUid, payload, deleted }) {
  const uid = requireText(payload.uid, 'معرّف الحساب', 1, 160);
  if (uid === actorUid) throw new Error('لا يمكن حذف حساب المالك.');
  const ref = doc(db, 'profiles', uid);
  const logRef = auditRef(db);
  await runTransaction(db, async (tx) => {
    const snapshot = await tx.get(ref);
    if (!snapshot.exists()) throw new Error('ملف الحساب غير موجود.');
    const beforeData = snapshot.data();
    const status = deleted ? 'deleted' : 'active';
    tx.update(ref, { platformStatus: status, updatedAt: serverTimestamp() });
    writeAudit(tx, logRef, actorUid, deleted ? 'account.delete' : 'account.restore',
      'account', uid,
      { platformStatus: beforeData.platformStatus || 'active' },
      { platformStatus: status });
  });
}

async function transitionReservation({ db, actorUid, payload }) {
  const shopId = requireText(payload.shopId, 'معرّف المحل', 1, 160);
  const reservationId = requireText(payload.reservationId, 'معرّف الحجز', 1, 160);
  const nextStatus = payload.status;
  const reservationRef = doc(db, 'shops', shopId, 'reservations', reservationId);
  const metaRef = doc(db, 'shops', shopId, 'meta', 'queue');
  const publicQueueRef = doc(db, 'shops', shopId, 'publicQueue', reservationId);
  const logRef = auditRef(db);

  await runTransaction(db, async (tx) => {
    const reservationSnapshot = await tx.get(reservationRef);
    if (!reservationSnapshot.exists()) throw new Error('الحجز غير موجود.');
    const beforeData = reservationSnapshot.data();
    const currentStatus = beforeData.status;
    if (!allowedTransitions[currentStatus]?.includes(nextStatus)) {
      throw new Error('انتقال الحالة المطلوب غير مسموح.');
    }
    const terminal = terminalStatuses.has(nextStatus);
    const customerId = beforeData.customerId;
    const activeRef = terminal && typeof customerId === 'string' && customerId.length
      ? doc(db, 'activeReservations', customerId)
      : null;
    const metaSnapshot = terminal ? await tx.get(metaRef) : null;
    const activeSnapshot = activeRef ? await tx.get(activeRef) : null;
    if (terminal) {
      const count = metaSnapshot?.data()?.activeCount;
      if (!Number.isInteger(count) || count <= 0) {
        throw new Error('عداد الطابور غير متوافق؛ أوقفنا العملية لحماية البيانات.');
      }
      if (activeRef) {
        const active = activeSnapshot?.data();
        if (!activeSnapshot?.exists()
          || active.shopId !== shopId
          || active.reservationId !== reservationId
          || active.customerId !== customerId) {
          throw new Error('مرجع الدور النشط غير متطابق؛ لم يتم تغيير الطابور.');
        }
      }
    }
    const changes = {
      status: nextStatus,
      updatedAt: serverTimestamp(),
      updatedBy: actorUid,
      ...(nextStatus === 'called' ? { calledAt: serverTimestamp() } : {}),
      ...(nextStatus === 'serving' ? { startedAt: serverTimestamp() } : {}),
      ...(nextStatus === 'completed' ? { completedAt: serverTimestamp() } : {}),
    };
    tx.update(reservationRef, changes);
    if (terminal) {
      tx.delete(publicQueueRef);
      if (activeRef) tx.delete(activeRef);
      tx.update(metaRef, {
        activeCount: metaSnapshot.data().activeCount - 1,
        lastTransitionReservationId: reservationId,
        updatedAt: serverTimestamp(),
      });
    } else {
      tx.update(publicQueueRef, {
        queueNumber: beforeData.queueNumber,
        status: nextStatus,
        updatedAt: serverTimestamp(),
      });
    }
    writeAudit(
      tx,
      logRef,
      actorUid,
      'reservation.transition',
      'reservation',
      `${shopId}/${reservationId}`,
      { status: currentStatus, queueNumber: beforeData.queueNumber },
      { status: nextStatus, queueNumber: beforeData.queueNumber },
    );
  });
}

export async function performOwnerAction({ db, actorUid, name, payload }) {
  if (!db || !actorUid) throw new Error('جلسة المالك غير متاحة.');
  switch (name) {
    case 'adminUpdateShop':
      return updateShop({ db, actorUid, payload });
    case 'adminUpdateAccountProfile':
      return updateAccount({ db, actorUid, payload });
    case 'adminSetAccountStatus':
      return updateAccount({ db, actorUid, payload, suspended: Boolean(payload.suspended) });
    case 'adminDeleteAccount':
      return setAccountDeleted({ db, actorUid, payload, deleted: true });
    case 'adminRestoreAccount':
      return setAccountDeleted({ db, actorUid, payload, deleted: false });
    case 'adminArchiveShop':
      return archiveShop({ db, actorUid, payload, archived: true });
    case 'adminRestoreShop':
      return archiveShop({ db, actorUid, payload, archived: false });
    case 'adminUpdateSubscription':
      return updateSubscription({ db, actorUid, payload });
    case 'adminTransitionReservation':
      return transitionReservation({ db, actorUid, payload });
    default:
      throw new Error('هذه العملية الإدارية غير معروفة أو غير مدعومة.');
  }
}
