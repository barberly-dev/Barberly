import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { canTransitionReservation, isTerminalReservationStatus, activeReservationMatches } from './queue';

const db = () => getFirestore();
const REGION = 'europe-west1';

type AdminRequest = {
  auth?: { uid: string; token?: { email_verified?: boolean } } | null;
  data?: Record<string, unknown>;
};

async function requirePlatformOwner(request: AdminRequest): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'يجب تسجيل الدخول أولاً.');
  if (request.auth?.token?.email_verified !== true) {
    throw new HttpsError('permission-denied', 'أكد بريد المالك الإلكتروني أولاً.');
  }
  const admin = await db().doc('admins/' + uid).get();
  if (!admin.exists || admin.data()?.role !== 'owner') {
    throw new HttpsError('permission-denied', 'هذه العملية متاحة لمالك المنصة فقط.');
  }
  return uid;
}

function text(value: unknown, field: string, max = 120): string {
  if (typeof value !== 'string' || !value.trim() || value.trim().length > max) {
    throw new HttpsError('invalid-argument', 'قيمة غير صالحة: ' + field);
  }
  return value.trim();
}

function millis(value: unknown, field: string): Timestamp | null {
  if (value === null || value === undefined || value === '') return null;
  if (typeof value !== 'number' || !Number.isSafeInteger(value)
      || value < Date.UTC(2020, 0, 1) || value > Date.UTC(2100, 0, 1)) {
    throw new HttpsError('invalid-argument', 'تاريخ غير صالح: ' + field);
  }
  return Timestamp.fromMillis(value);
}

async function audit(actor: string, action: string, targetType: string, targetId: string,
  before: Record<string, unknown>, after: Record<string, unknown>) {
  await db().collection('adminAuditLogs').add({
    actorUid: actor, action, targetType, targetId,
    before, after, createdAt: FieldValue.serverTimestamp(),
  });
}

export const adminUpdateShop = onCall({ region: REGION }, async (request) => {
  const actor = await requirePlatformOwner(request);
  const shopId = text(request.data?.shopId, 'shopId', 100);
  const shopRef = db().doc('shops/' + shopId);
  const allowed: Record<string, unknown> = {};
  const input = request.data ?? {};
  if (input.name !== undefined) allowed.name = text(input.name, 'اسم المحل', 80);
  if (input.city !== undefined) allowed.city = text(input.city, 'المدينة', 80);
  if (input.phone !== undefined) {
    if (typeof input.phone !== 'string' || input.phone.trim().length > 24) {
      throw new HttpsError('invalid-argument', 'رقم الهاتف غير صالح.');
    }
    allowed.phone = input.phone.trim();
  }
  if (input.status !== undefined) {
    const status = text(input.status, 'status', 20);
    if (!['open', 'closed', 'suspended'].includes(status)) {
      throw new HttpsError('invalid-argument', 'حالة المحل غير مدعومة.');
    }
    allowed.status = status;
  }
  if (input.queueCapacity !== undefined) {
    if (typeof input.queueCapacity !== 'number' || !Number.isSafeInteger(input.queueCapacity)
        || input.queueCapacity < 1 || input.queueCapacity > 1000) {
      throw new HttpsError('invalid-argument', 'سعة الطابور يجب أن تكون بين 1 و1000.');
    }
    allowed.queueCapacity = input.queueCapacity;
  }
  if (input.averageServiceMinutes !== undefined) {
    if (typeof input.averageServiceMinutes !== 'number' || !Number.isSafeInteger(input.averageServiceMinutes)
        || input.averageServiceMinutes < 5 || input.averageServiceMinutes > 120) {
      throw new HttpsError('invalid-argument', 'متوسط الخدمة يجب أن يكون بين 5 و120 دقيقة.');
    }
    allowed.averageServiceMinutes = input.averageServiceMinutes;
  }
  if (!Object.keys(allowed).length) throw new HttpsError('invalid-argument', 'لا توجد تغييرات لحفظها.');
  let before: Record<string, unknown> = {};
  await db().runTransaction(async (tx) => {
    const shop = await tx.get(shopRef);
    if (!shop.exists) throw new HttpsError('not-found', 'المحل غير موجود.');
    if (allowed.queueCapacity !== undefined) {
      const meta = await tx.get(shopRef.collection('meta').doc('queue'));
      const activeCount = meta.data()?.activeCount;
      if (typeof activeCount !== 'number' || !Number.isSafeInteger(activeCount)
          || activeCount < 0 || activeCount > (shop.data()?.queueCapacity ?? 1000)) {
        throw new HttpsError('failed-precondition', 'تعذر التحقق من عداد الطابور الحالي.');
      }
      if ((allowed.queueCapacity as number) < activeCount) {
        throw new HttpsError('failed-precondition', 'لا يمكن جعل سعة الطابور أقل من عدد الأدوار النشطة.');
      }
    }
    before = Object.fromEntries(Object.keys(allowed).map((key) => [key, shop.get(key) ?? null]));
    tx.update(shopRef, { ...allowed, updatedAt: FieldValue.serverTimestamp(), updatedBy: actor });
  });
  await audit(actor, 'shop.update', 'shop', shopId, before, allowed);
  return { success: true };
});

export const adminSetAccountStatus = onCall({ region: REGION }, async (request) => {
  const actor = await requirePlatformOwner(request);
  const targetUid = text(request.data?.uid, 'uid', 128);
  const suspended = request.data?.suspended;
  if (typeof suspended !== 'boolean') throw new HttpsError('invalid-argument', 'حالة التعليق غير صالحة.');
  if (targetUid === actor) throw new HttpsError('failed-precondition', 'لا يمكنك تعليق حساب المالك الذي تستخدمه.');
  const profileRef = db().doc('profiles/' + targetUid);
  const adminRef = db().doc('admins/' + targetUid);
  const [profile, admin] = await Promise.all([profileRef.get(), adminRef.get()]);
  if (!profile.exists) throw new HttpsError('not-found', 'ملف الحساب غير موجود.');
  if (admin.exists) throw new HttpsError('failed-precondition', 'لا يمكن تعليق حساب إداري من لوحة المنصة.');
  const previousStatus = profile.data()?.platformStatus ?? 'active';
  try {
    // BARBERLY suspension is enforced by platformStatus and app security rules.
    // Keep Firebase Authentication enabled so the user can still sign in.
    await profileRef.set({
      platformStatus: suspended ? 'suspended' : 'active',
      suspendedAt: suspended ? FieldValue.serverTimestamp() : FieldValue.delete(),
      suspendedBy: suspended ? actor : FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    await audit(actor, suspended ? 'account.suspend' : 'account.reactivate', 'profile', targetUid,
      { platformStatus: previousStatus, authDisabled: false },
      { platformStatus: suspended ? 'suspended' : 'active', authDisabled: false });
  } catch (error) {
    throw new HttpsError('internal', 'تعذر حفظ حالة الحساب داخل BARBERLY. لم يتم تعطيل تسجيل الدخول إلى Firebase.');
  }
  return { success: true, suspended, authDisabled: false };
});

export const adminUpdateSubscription = onCall({ region: REGION }, async (request) => {
  const actor = await requirePlatformOwner(request);
  const shopId = text(request.data?.shopId, 'shopId', 100);
  const plan = text(request.data?.plan, 'plan', 20);
  const status = text(request.data?.status, 'status', 20);
  if (!['free', 'monthly', 'yearly'].includes(plan)) {
    throw new HttpsError('invalid-argument', 'خطة الاشتراك غير معروفة.');
  }
  if (!['active', 'trial', 'expired', 'cancelled'].includes(status)) {
    throw new HttpsError('invalid-argument', 'حالة الاشتراك غير معروفة.');
  }
  const trialEndsAt = millis(request.data?.trialEndsAtMillis, 'trialEndsAt');
  const subscriptionEndsAt = millis(request.data?.subscriptionEndsAtMillis, 'subscriptionEndsAt');
  if (status === 'trial' && (!trialEndsAt || trialEndsAt.toMillis() <= Date.now())) {
    throw new HttpsError('invalid-argument', 'يجب أن يكون تاريخ نهاية الفترة التجريبية في المستقبل.');
  }
  if (status === 'active' && plan === 'free') {
    throw new HttpsError('invalid-argument', 'يجب اختيار الخطة الشهرية أو السنوية لتفعيل الاشتراك.');
  }
  if (status === 'active' && (!subscriptionEndsAt || subscriptionEndsAt.toMillis() <= Date.now())) {
    throw new HttpsError('invalid-argument', 'يجب أن يكون تاريخ نهاية الاشتراك المدفوع في المستقبل.');
  }
  const shopRef = db().doc('shops/' + shopId);
  let before: Record<string, unknown> = {};
  const after = {
    subscriptionStatus: status,
    plan,
    subscriptionPlan: plan,
    trialEndsAt: trialEndsAt ?? FieldValue.delete(),
    subscriptionEndsAt: subscriptionEndsAt ?? FieldValue.delete(),
    subscriptionUpdatedAt: FieldValue.serverTimestamp(),
    subscriptionUpdatedBy: actor,
  };
  await db().runTransaction(async (tx) => {
    const shop = await tx.get(shopRef);
    if (!shop.exists) throw new HttpsError('not-found', 'المحل غير موجود.');
    before = {
      subscriptionStatus: shop.get('subscriptionStatus') ?? shop.get('subscription.status') ?? null,
      plan: shop.get('plan') ?? shop.get('subscriptionPlan') ?? null,
      trialEndsAt: shop.get('trialEndsAt') ?? null,
      subscriptionEndsAt: shop.get('subscriptionEndsAt') ?? null,
    };
    tx.set(shopRef, after, { merge: true });
  });
  await audit(actor, 'subscription.update', 'shop', shopId, before,
    { subscriptionStatus: status, plan, trialEndsAtMillis: trialEndsAt?.toMillis() ?? null,
      subscriptionEndsAtMillis: subscriptionEndsAt?.toMillis() ?? null });
  return { success: true };
});

export const adminTransitionReservation = onCall({ region: REGION }, async (request) => {
  const actor = await requirePlatformOwner(request);
  const shopId = text(request.data?.shopId, 'shopId', 100);
  const reservationId = text(request.data?.reservationId, 'reservationId', 120);
  const nextStatus = text(request.data?.status, 'status', 24);
  if (!['called', 'serving', 'completed', 'cancelled', 'skipped'].includes(nextStatus)) {
    throw new HttpsError('invalid-argument', 'حالة الحجز غير مدعومة.');
  }
  const shopRef = db().doc('shops/' + shopId);
  const reservationRef = shopRef.collection('reservations').doc(reservationId);
  const metaRef = shopRef.collection('meta').doc('queue');
  const publicQueueRef = shopRef.collection('publicQueue').doc(reservationId);
  let previousStatus = '';
  await db().runTransaction(async (tx) => {
    const reservation = await tx.get(reservationRef);
    if (!reservation.exists) throw new HttpsError('not-found', 'الحجز غير موجود.');
    const data = reservation.data()!;
    previousStatus = String(data.status ?? '');
    if (data.shopId !== shopId || !canTransitionReservation(previousStatus, nextStatus)) {
      throw new HttpsError('failed-precondition', 'انتقال الحالة غير مسموح أو بيانات المحل غير متطابقة.');
    }
    const terminal = isTerminalReservationStatus(nextStatus);
    const meta = await tx.get(metaRef);
    const shop = terminal ? await tx.get(shopRef) : null;
    const customerId = data.customerId;
    if (customerId !== null && (typeof customerId !== 'string' || !customerId)) {
      throw new HttpsError('failed-precondition', 'مرجع الزبون غير صالح.');
    }
    const activeRef = typeof customerId === 'string' ? db().doc('activeReservations/' + customerId) : null;
    const active = terminal && activeRef ? await tx.get(activeRef) : null;
    const queueNumber = data.queueNumber;
    if (typeof queueNumber !== 'number' || !Number.isSafeInteger(queueNumber) || queueNumber < 1) {
      throw new HttpsError('failed-precondition', 'رقم الدور غير صالح.');
    }
    if (terminal) {
      if (!shop?.exists) throw new HttpsError('failed-precondition', 'المحل المرتبط بالحجز غير موجود.');
      const capacity = shop.data()?.queueCapacity;
      const count = meta.data()?.activeCount;
      const sequence = meta.data()?.sequence;
      if (typeof capacity !== 'number' || !Number.isSafeInteger(capacity)
          || typeof count !== 'number' || !Number.isSafeInteger(count) || count < 1 || count > capacity
          || typeof sequence !== 'number' || !Number.isSafeInteger(sequence) || sequence < 0) {
        throw new HttpsError('failed-precondition', 'عداد الطابور غير متوافق؛ لم يتم تغيير الحجز.');
      }
      if (activeRef && (!active?.exists || !activeReservationMatches(active.data(), {
        shopId, reservationId, customerId: customerId as string,
      }))) {
        throw new HttpsError('failed-precondition', 'مرجع الحجز النشط مفقود أو لا يطابق الدور.');
      }
      if (activeRef) tx.delete(activeRef);
      tx.delete(publicQueueRef);
      tx.set(metaRef, { activeCount: count - 1, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    } else {
      tx.set(publicQueueRef, { queueNumber, status: nextStatus, updatedAt: FieldValue.serverTimestamp() });
    }
    tx.update(reservationRef, {
      status: nextStatus, updatedAt: FieldValue.serverTimestamp(), updatedBy: actor,
      ...(nextStatus === 'called' ? { calledAt: FieldValue.serverTimestamp() } : {}),
      ...(nextStatus === 'serving' ? { startedAt: FieldValue.serverTimestamp() } : {}),
      ...(nextStatus === 'completed' ? { completedAt: FieldValue.serverTimestamp() } : {}),
    });
  });
  await audit(actor, 'reservation.transition', 'reservation', reservationId,
    { shopId, status: previousStatus }, { shopId, status: nextStatus });
  return { success: true, status: nextStatus };
});

export const adminUpdateAccountProfile = onCall({ region: REGION }, async (request) => {
  const actor = await requirePlatformOwner(request);
  const uid = text(request.data?.uid, 'uid', 128);
  const displayName = text(request.data?.displayName, 'اسم الحساب', 80);
  const phoneNumber = text(request.data?.phoneNumber, 'رقم الهاتف', 16);
  if (!/^\+213[0-9]{9}$/.test(phoneNumber)) {
    throw new HttpsError('invalid-argument', 'رقم الهاتف يجب أن يكون بالصيغة الجزائرية +213 متبوعاً بتسعة أرقام.');
  }
  const profileRef = db().doc('profiles/' + uid);
  const adminRef = db().doc('admins/' + uid);
  let before: Record<string, unknown> = {};
  await db().runTransaction(async (tx) => {
    const [profile, admin] = await Promise.all([tx.get(profileRef), tx.get(adminRef)]);
    if (!profile.exists) throw new HttpsError('not-found', 'ملف الحساب غير موجود.');
    if (admin.exists || !['barber', 'customer'].includes(String(profile.data()?.role))) {
      throw new HttpsError('failed-precondition', 'هذا الحساب الإداري أو نوعه غير قابل للتعديل من لوحة المالك.');
    }
    before = { displayName: profile.get('displayName') ?? null, phoneNumber: profile.get('phoneNumber') ?? null };
    tx.update(profileRef, { displayName, phoneNumber, updatedAt: FieldValue.serverTimestamp(), updatedBy: actor });
  });
  await audit(actor, 'account.profile.update', 'profile', uid, before, { displayName, phoneNumber });
  return { success: true };
});


function jsonSafe(value: unknown): unknown {
  if (value instanceof Timestamp) return value.toMillis();
  if (Array.isArray(value)) return value.map(jsonSafe);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.entries(value as Record<string, unknown>)
      .map(([key, child]) => [key, jsonSafe(child)]));
  }
  return value;
}

export const adminListAuditLogs = onCall({ region: REGION }, async (request) => {
  await requirePlatformOwner(request);
  const requestedLimit = request.data?.limit;
  const take = requestedLimit === undefined ? 100 : requestedLimit;
  if (typeof take !== 'number' || !Number.isSafeInteger(take) || take < 1 || take > 100) {
    throw new HttpsError('invalid-argument', 'عدد سجلات التدقيق يجب أن يكون بين 1 و100.');
  }
  const snapshot = await db().collection('adminAuditLogs')
    .orderBy('createdAt', 'desc')
    .limit(take)
    .get();
  return {
    logs: snapshot.docs.map((entry) => {
      const data = entry.data();
      return {
        id: entry.id,
        actorUid: String(data.actorUid ?? ''),
        action: String(data.action ?? ''),
        targetType: String(data.targetType ?? ''),
        targetId: String(data.targetId ?? ''),
        createdAtMillis: data.createdAt instanceof Timestamp ? data.createdAt.toMillis() : null,
        before: jsonSafe(data.before ?? {}),
        after: jsonSafe(data.after ?? {}),
      };
    }),
  };
});
