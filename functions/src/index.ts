import { createHash, randomBytes } from 'node:crypto';
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { activeReservationMatches, canTransitionReservation, isInvitationExpired, isTerminalReservationStatus } from './queue';

initializeApp();
const db = getFirestore();
const REGION = 'europe-west1';

function uidOf(request: { auth?: { uid: string; token?: { email_verified?: boolean } } | null }): string {
  if (!request.auth?.uid) throw new HttpsError('unauthenticated', 'يجب تسجيل الدخول أولاً.');
  if (request.auth.token?.email_verified !== true) {
    throw new HttpsError('permission-denied', 'أكد بريدك الإلكتروني قبل استعمال خدمات BARBERLY.');
  }
  return request.auth.uid;
}

function requiredText(value: unknown, label: string, max = 120): string {
  if (typeof value !== 'string' || value.trim().length === 0 || value.trim().length > max) {
    throw new HttpsError('invalid-argument', 'قيمة غير صالحة: ' + label);
  }
  return value.trim();
}

function queueInteger(value: unknown, min: number, max: number): number {
  if (
    typeof value !== 'number'
    || !Number.isSafeInteger(value)
    || value < min
    || value > max
  ) {
    throw new HttpsError(
      'failed-precondition',
      'بيانات الطابور غير متوافقة. راجع إعدادات المحل قبل استقبال حجوزات جديدة.',
    );
  }
  return value;
}

function assertSubscriptionActive(shopData: Record<string, unknown>): void {
  const status = shopData.subscriptionStatus;
  if (status === 'trial') {
    const explicitEnd = shopData.trialEndsAt;
    const startedAt = shopData.trialStartedAt;
    const endMillis = explicitEnd instanceof Timestamp
      ? explicitEnd.toMillis()
      : startedAt instanceof Timestamp
        ? startedAt.toMillis() + 14 * 24 * 60 * 60 * 1000
        : 0;
    if (endMillis <= Date.now()) {
      throw new HttpsError('failed-precondition', 'انتهت الفترة التجريبية لهذا المحل. يجب تفعيل اشتراك جديد.');
    }
    return;
  }
  if (status === 'active') {
    if (!['monthly', 'yearly'].includes(String(shopData.plan))) {
      throw new HttpsError('failed-precondition', 'اختر خطة شهرية أو سنوية لتفعيل الاشتراك.');
    }
    const end = shopData.subscriptionEndsAt;
    if (!(end instanceof Timestamp) || end.toMillis() <= Date.now()) {
      throw new HttpsError('failed-precondition', 'انتهت صلاحية الاشتراك. حدّث تاريخ الانتهاء قبل استقبال حجوزات جديدة.');
    }
    return;
  }
  throw new HttpsError('failed-precondition', 'هذا المحل لا يملك اشتراكاً صالحاً لاستقبال الحجوزات.');
}

function readQueueState(
  shopData: Record<string, unknown>,
  metaData: Record<string, unknown>,
): {
  activeCount: number;
  sequence: number;
  queueCapacity: number;
  averageServiceMinutes: number;
} {
  const queueCapacity = queueInteger(shopData.queueCapacity, 1, 1000);
  return {
    activeCount: queueInteger(metaData.activeCount, 0, queueCapacity),
    sequence: queueInteger(metaData.sequence, 0, Number.MAX_SAFE_INTEGER - 1),
    queueCapacity,
    averageServiceMinutes: queueInteger(shopData.averageServiceMinutes, 5, 120),
  };
}

export const createShop = onCall({ region: REGION }, async (request) => {
  const uid = uidOf(request);
  const name = requiredText(request.data?.name, 'اسم المحل', 80);
  const city = requiredText(request.data?.city, 'المدينة', 80);
  const phone = typeof request.data?.phone === 'string' ? request.data.phone.trim().slice(0, 24) : '';
  const profileRef = db.doc('profiles/' + uid);
  const profile = await profileRef.get();
  if (!profile.exists || profile.data()?.role !== 'barber') {
    throw new HttpsError('permission-denied', 'أنشئ حساب الحلاق أولاً.');
  }
  if (profile.data()?.shopId) throw new HttpsError('already-exists', 'هذا الحساب مرتبط بمحل بالفعل.');

  const shopRef = db.collection('shops').doc();
  const memberRef = shopRef.collection('members').doc(uid);
  await db.runTransaction(async (transaction) => {
    const freshProfile = await transaction.get(profileRef);
    if (!freshProfile.exists || freshProfile.data()?.role !== 'barber') {
      throw new HttpsError('permission-denied', 'أنشئ حساب الحلاق أولاً.');
    }
    if (freshProfile.data()?.shopId) throw new HttpsError('already-exists', 'هذا الحساب مرتبط بمحل بالفعل.');
    transaction.set(shopRef, {
      ownerId: uid,
      name,
      city,
      phone,
      status: 'open',
      subscriptionStatus: 'trial',
      plan: 'free',
      subscriptionPlan: 'free',
      trialStartedAt: FieldValue.serverTimestamp(),
      trialEndsAt: Timestamp.fromMillis(Date.now() + 14 * 24 * 60 * 60 * 1000),
      queueCapacity: 25,
      averageServiceMinutes: 20,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(memberRef, {
      uid,
      role: 'owner',
      displayName: freshProfile.data()?.displayName ?? '',
      joinedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(profileRef, {
      shopId: shopRef.id,
      shopName: name,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    transaction.set(shopRef.collection('meta').doc('queue'), {
      sequence: 0,
      activeCount: 0,
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return { shopId: shopRef.id, shopName: name };
});

export const createInvitation = onCall({ region: REGION }, async (request) => {
  const uid = uidOf(request);
  const shopId = requiredText(request.data?.shopId, 'shopId', 100);
  const shopRef = db.doc('shops/' + shopId);
  const memberRef = shopRef.collection('members').doc(uid);
  const token = randomBytes(24).toString('hex');
  const tokenHash = createHash('sha256').update(token).digest('hex');
  const invitationRef = db.doc('invitations/' + tokenHash);
  const expiresAt = Timestamp.fromMillis(Date.now() + 15 * 60 * 1000);
  let shopName = '';

  await db.runTransaction(async (transaction) => {
    const member = await transaction.get(memberRef);
    const shop = await transaction.get(shopRef);
    if (!member.exists || !['owner', 'staff'].includes(String(member.data()?.role))) {
      throw new HttpsError('permission-denied', 'هذه العملية متاحة لطاقم المحل فقط.');
    }
    if (!shop.exists) throw new HttpsError('not-found', 'المحل غير موجود.');
    shopName = String(shop.data()?.name ?? '');
    transaction.create(invitationRef, {
      shopId,
      createdBy: uid,
      createdAt: FieldValue.serverTimestamp(),
      expiresAt,
      used: false,
    });
  });
  return { token, expiresAtMillis: expiresAt.toMillis(), shopName };
});

export const joinShop = onCall({ region: REGION }, async (request) => {
  const uid = uidOf(request);
  const token = requiredText(request.data?.token, 'رمز الدعوة', 128);
  const profileRef = db.doc('profiles/' + uid);
  const tokenHash = createHash('sha256').update(token).digest('hex');
  const invitationRef = db.doc('invitations/' + tokenHash);
  let result: { shopId: string; shopName: string } | undefined;

  await db.runTransaction(async (transaction) => {
    const profile = await transaction.get(profileRef);
    if (!profile.exists || profile.data()?.role !== 'customer') {
      throw new HttpsError('permission-denied', 'يجب استخدام حساب زبون للانضمام.');
    }
    if (profile.data()?.shopId) throw new HttpsError('already-exists', 'حسابك مرتبط بمحل بالفعل.');
    const invitation = await transaction.get(invitationRef);
    if (!invitation.exists) throw new HttpsError('not-found', 'رمز الدعوة غير صالح.');
    const invite = invitation.data()!;
    if (invite.used === true) throw new HttpsError('already-exists', 'تم استخدام رمز الدعوة من قبل.');
    if (!(invite.expiresAt instanceof Timestamp) || isInvitationExpired(invite.expiresAt.toMillis())) {
      throw new HttpsError('deadline-exceeded', 'انتهت صلاحية رمز الدعوة. اطلب رمزاً جديداً من الحلاق.');
    }
    const shopId = String(invite.shopId);
    const shopRef = db.doc('shops/' + shopId);
    const shop = await transaction.get(shopRef);
    if (!shop.exists) throw new HttpsError('not-found', 'المحل المرتبط بالدعوة غير موجود.');
    const memberRef = shopRef.collection('members').doc(uid);
    transaction.set(memberRef, {
      uid,
      role: 'customer',
      displayName: profile.data()?.displayName ?? '',
      joinedAt: FieldValue.serverTimestamp(),
    });
    transaction.update(invitationRef, { used: true, usedBy: uid, usedAt: FieldValue.serverTimestamp() });
    transaction.set(profileRef, {
      shopId,
      shopName: shop.data()?.name ?? '',
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    result = { shopId, shopName: String(shop.data()?.name ?? '') };
  });
  return result!;
});

export const createReservation = onCall({ region: REGION }, async (request) => {
  const uid = uidOf(request);
  const shopId = requiredText(request.data?.shopId, 'shopId', 100);
  const profileRef = db.doc('profiles/' + uid);
  const shopRef = db.doc('shops/' + shopId);
  const memberRef = shopRef.collection('members').doc(uid);
  const activeRef = db.doc('activeReservations/' + uid);
  const metaRef = shopRef.collection('meta').doc('queue');
  const reservationRef = shopRef.collection('reservations').doc();
  const publicQueueRef = shopRef.collection('publicQueue').doc(reservationRef.id);
  let response: { reservationId: string; queueNumber: number; estimatedWaitMinutes: number } | undefined;

  await db.runTransaction(async (transaction) => {
    const profile = await transaction.get(profileRef);
    const member = await transaction.get(memberRef);
    const shop = await transaction.get(shopRef);
    const active = await transaction.get(activeRef);
    const meta = await transaction.get(metaRef);

    if (
      !profile.exists
      || profile.data()?.role !== 'customer'
      || profile.data()?.shopId !== shopId
      || !member.exists
      || member.data()?.role !== 'customer'
    ) {
      throw new HttpsError('permission-denied', 'يجب الانضمام إلى هذا المحل بدعوة صالحة أولاً.');
    }
    if (!shop.exists || shop.data()?.status !== 'open') {
      throw new HttpsError('failed-precondition', 'المحل مغلق ولا يستقبل الحجوزات حالياً.');
    }
    assertSubscriptionActive(shop.data() ?? {});
    if (active.exists) throw new HttpsError('already-exists', 'لديك حجز نشط بالفعل في هذا المحل.');
    const queue = readQueueState(shop.data() ?? {}, meta.data() ?? {});
    const { activeCount, sequence, queueCapacity, averageServiceMinutes } = queue;
    if (activeCount >= queueCapacity) {
      throw new HttpsError('resource-exhausted', 'اكتملت سعة الطابور حالياً.');
    }
    const queueNumber = sequence + 1;
    const estimatedWaitMinutes = activeCount * averageServiceMinutes;
    transaction.set(reservationRef, {
      shopId,
      customerId: uid,
      customerName: profile.data()?.displayName ?? '',
      customerPhone: profile.data()?.phoneNumber ?? '',
      queueNumber,
      status: 'waiting',
      source: 'remote',
      estimatedWaitMinutes,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(publicQueueRef, {
      queueNumber,
      status: 'waiting',
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(activeRef, {
      shopId,
      reservationId: reservationRef.id,
      customerId: uid,
      createdAt: FieldValue.serverTimestamp(),
    });
    transaction.set(metaRef, {
      sequence: queueNumber,
      activeCount: activeCount + 1,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    response = { reservationId: reservationRef.id, queueNumber, estimatedWaitMinutes };
  });
  return response!;
});

export const createWalkInReservation = onCall({ region: REGION }, async (request) => {
  const uid = uidOf(request);
  const shopId = requiredText(request.data?.shopId, 'shopId', 100);
  const customerName = requiredText(request.data?.customerName, 'اسم الزبون', 80);
  const customerPhone = typeof request.data?.customerPhone === 'string' ? request.data.customerPhone.trim().slice(0, 24) : '';
  const shopRef = db.doc('shops/' + shopId);
  const memberRef = shopRef.collection('members').doc(uid);
  const metaRef = shopRef.collection('meta').doc('queue');
  const reservationRef = shopRef.collection('reservations').doc();
  const publicQueueRef = shopRef.collection('publicQueue').doc(reservationRef.id);
  let queueNumber = 0;
  await db.runTransaction(async (transaction) => {
    const member = await transaction.get(memberRef);
    const shop = await transaction.get(shopRef);
    const meta = await transaction.get(metaRef);
    if (!member.exists || !['owner', 'staff'].includes(String(member.data()?.role))) {
      throw new HttpsError('permission-denied', 'هذه العملية متاحة لطاقم المحل فقط.');
    }
    if (!shop.exists || shop.data()?.status !== 'open') throw new HttpsError('failed-precondition', 'افتح المحل قبل إضافة زبون للطابور.');
    assertSubscriptionActive(shop.data() ?? {});
    const queue = readQueueState(shop.data() ?? {}, meta.data() ?? {});
    const { activeCount, sequence, queueCapacity, averageServiceMinutes } = queue;
    if (activeCount >= queueCapacity) throw new HttpsError('resource-exhausted', 'وصل الطابور إلى الحد الأقصى.');
    queueNumber = sequence + 1;
    transaction.set(reservationRef, {
      shopId,
      customerId: null,
      customerName,
      customerPhone,
      queueNumber,
      status: 'waiting',
      source: 'walk_in',
      estimatedWaitMinutes: activeCount * averageServiceMinutes,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(publicQueueRef, {
      queueNumber,
      status: 'waiting',
      updatedAt: FieldValue.serverTimestamp(),
    });
    transaction.set(metaRef, { sequence: queueNumber, activeCount: activeCount + 1, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  });
  return { reservationId: reservationRef.id, queueNumber };
});

export const transitionReservation = onCall({ region: REGION }, async (request) => {
  const uid = uidOf(request);
  const shopId = requiredText(request.data?.shopId, 'shopId', 100);
  const reservationId = requiredText(request.data?.reservationId, 'reservationId', 120);
  const nextStatus = requiredText(request.data?.status, 'status', 24);
  if (!['called', 'serving', 'completed', 'cancelled', 'skipped'].includes(nextStatus)) {
    throw new HttpsError('invalid-argument', 'حالة الدور غير معروفة.');
  }

  const shopRef = db.doc('shops/' + shopId);
  const reservationRef = shopRef.collection('reservations').doc(reservationId);
  const metaRef = shopRef.collection('meta').doc('queue');
  const publicQueueRef = shopRef.collection('publicQueue').doc(reservationId);

  await db.runTransaction(async (transaction) => {
    const reservation = await transaction.get(reservationRef);
    if (!reservation.exists) throw new HttpsError('not-found', 'الحجز غير موجود.');
    const data = reservation.data()!;
    const customerCancel = data.customerId === uid && nextStatus === 'cancelled';
    let member;
    if (!customerCancel) {
      member = await transaction.get(shopRef.collection('members').doc(uid));
      if (!member.exists || !['owner', 'staff'].includes(String(member.data()?.role))) {
        throw new HttpsError('permission-denied', 'ليست لديك صلاحية لتغيير حالة هذا الدور.');
      }
    } else if (data.status !== 'waiting' && data.status !== 'called') {
      throw new HttpsError('failed-precondition', 'لا يمكن إلغاء الدور بعد بدء الخدمة.');
    }

    if (!customerCancel && !canTransitionReservation(String(data.status), nextStatus)) {
      throw new HttpsError('failed-precondition', 'انتقال الحالة غير مسموح.');
    }

    const terminal = isTerminalReservationStatus(nextStatus);
    const meta = await transaction.get(metaRef);
    const shop = terminal ? await transaction.get(shopRef) : null;
    if (data.shopId !== shopId) {
      throw new HttpsError('failed-precondition', 'المحل المسجل في الحجز لا يطابق مسار الطابور.');
    }
    const queueNumber = queueInteger(data.queueNumber, 1, Number.MAX_SAFE_INTEGER);
    const customerId = data.customerId;
    if (customerId !== null && (typeof customerId !== 'string' || customerId.length === 0)) {
      throw new HttpsError('failed-precondition', 'مرجع الزبون في الحجز غير صالح.');
    }
    const activeRef = customerId === null ? null : db.doc('activeReservations/' + customerId);
    const active = terminal && activeRef ? await transaction.get(activeRef) : null;

    transaction.update(reservationRef, {
      status: nextStatus,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: uid,
      ...(nextStatus === 'called' ? { calledAt: FieldValue.serverTimestamp() } : {}),
      ...(nextStatus === 'serving' ? { startedAt: FieldValue.serverTimestamp() } : {}),
      ...(nextStatus === 'completed' ? { completedAt: FieldValue.serverTimestamp() } : {}),
    });

    if (terminal) {
      if (!shop?.exists) {
        throw new HttpsError('failed-precondition', 'المحل المرتبط بالحجز غير موجود.');
      }
      const capacity = queueInteger(shop.data()?.queueCapacity, 1, 1000);
      const currentActiveCount = queueInteger(meta.data()?.activeCount, 1, capacity);
      queueInteger(meta.data()?.sequence, 0, Number.MAX_SAFE_INTEGER - 1);
      if (activeRef) {
        if (!active?.exists || !activeReservationMatches(active.data(), {
          shopId,
          reservationId,
          customerId: customerId as string,
        })) {
          throw new HttpsError('failed-precondition', 'مرجع الحجز النشط مفقود أو لا يطابق الدور الحالي.');
        }
        transaction.delete(activeRef);
      }
      transaction.delete(publicQueueRef);
      transaction.set(
        metaRef,
        { activeCount: currentActiveCount - 1, updatedAt: FieldValue.serverTimestamp() },
        { merge: true },
      );
    } else {
      transaction.set(publicQueueRef, {
        queueNumber,
        status: nextStatus,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  });
  return { success: true, status: nextStatus };
});

export const setShopStatus = onCall({ region: REGION }, async (request) => {
  const uid = uidOf(request);
  const shopId = requiredText(request.data?.shopId, 'shopId', 100);
  const status = requiredText(request.data?.status, 'status', 20);
  if (!['open', 'closed'].includes(status)) throw new HttpsError('invalid-argument', 'حالة المحل غير صحيحة.');
  const shopRef = db.doc('shops/' + shopId);
  const memberRef = shopRef.collection('members').doc(uid);

  await db.runTransaction(async (transaction) => {
    const member = await transaction.get(memberRef);
    const shop = await transaction.get(shopRef);
    if (!member.exists || !['owner', 'staff'].includes(String(member.data()?.role))) {
      throw new HttpsError('permission-denied', 'هذه العملية متاحة لطاقم المحل فقط.');
    }
    if (!shop.exists) throw new HttpsError('not-found', 'المحل غير موجود.');
    transaction.update(shopRef, {
      status,
      updatedAt: FieldValue.serverTimestamp(),
      updatedBy: uid,
    });
  });
  return { success: true, status };
});

export * from './admin';
