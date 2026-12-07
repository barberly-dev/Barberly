import { strict as assert } from 'node:assert';
import { randomBytes, createHash } from 'node:crypto';
import { test } from 'node:test';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';

const projectId = 'demo-barberly-rules';
const region = 'europe-west1';
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST ?? '127.0.0.1:9099';
const firestoreHost = process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8080';
const functionsHost = process.env.FUNCTIONS_EMULATOR_HOST ?? '127.0.0.1:5001';

process.env.GCLOUD_PROJECT = projectId;
process.env.FIREBASE_AUTH_EMULATOR_HOST = authHost;
process.env.FIRESTORE_EMULATOR_HOST = firestoreHost;

const app = initializeApp({ projectId }, 'barberly-callable-emulator-tests');
const auth = getAuth(app);
const db = getFirestore(app);
const createdUsers = [];

async function createIdentity(label, emailVerified = true) {
  const uid = `${label}-${randomBytes(6).toString('hex')}`;
  await auth.createUser({
    uid,
    email: `${uid}@example.com`,
    emailVerified,
  });
  createdUsers.push(uid);
  const customToken = await auth.createCustomToken(uid);
  const signInResponse = await fetch(
    `http://${authHost}/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=emulator-api-key`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ token: customToken, returnSecureToken: true }),
    },
  );
  const signInBody = await signInResponse.json();
  assert.equal(signInResponse.ok, true, JSON.stringify(signInBody));
  assert.equal(typeof signInBody.idToken, 'string');
  return { uid, idToken: signInBody.idToken };
}

async function createProfile(uid, role, displayName) {
  await db.doc(`profiles/${uid}`).set({
    uid,
    role,
    displayName,
    email: `${uid}@example.com`,
    phoneNumber: '+213551234567',
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
}

async function callFunction(name, data, idToken) {
  const headers = { 'Content-Type': 'application/json' };
  if (idToken) headers.Authorization = `Bearer ${idToken}`;
  const response = await fetch(
    `http://${functionsHost}/${projectId}/${region}/${name}`,
    {
      method: 'POST',
      headers,
      body: JSON.stringify({ data }),
    },
  );
  const body = await response.json();
  if (body.error) {
    const error = new Error(body.error.message ?? `${name} failed`);
    error.status = body.error.status ?? body.error.code;
    throw error;
  }
  assert.equal(response.status, 200, JSON.stringify(body));
  return body.result ?? body.data;
}

async function expectFunctionError(name, data, idToken, expectedStatus) {
  await assert.rejects(
    callFunction(name, data, idToken),
    (error) => {
      assert.equal(error.status, expectedStatus);
      return true;
    },
  );
}

test('Firebase Auth accepts internal phone/password aliases without email verification', async () => {
  const uid = `phone-password-${randomBytes(6).toString('hex')}`;
  const email = 'phone_213551234567@phone.barberly.invalid';
  const user = await auth.createUser({
    uid,
    email,
    password: 'Barberly-emulator-test-123!',
    emailVerified: false,
  });
  createdUsers.push(uid);
  assert.equal(user.email, email);
  assert.equal(user.emailVerified, false);
  assert.equal((await auth.getUserByEmail(email)).uid, uid);
});

test('callable backend supports the complete private-invitation and queue lifecycle', async () => {
  try {
    const barber = await createIdentity('barber');
    const customer = await createIdentity('customer');
    const secondCustomer = await createIdentity('second-customer');
    const expiredCustomer = await createIdentity('expired-customer');
    const unverifiedBarber = await createIdentity('unverified-barber', false);

    await createProfile(barber.uid, 'barber', 'BARBERLY Owner');
    await createProfile(customer.uid, 'customer', 'BARBERLY Customer');
    await createProfile(secondCustomer.uid, 'customer', 'Second Customer');
    await createProfile(expiredCustomer.uid, 'customer', 'Expired Customer');
    await createProfile(unverifiedBarber.uid, 'barber', 'Unverified Barber');

    await expectFunctionError(
      'createShop',
      { name: 'Unverified Shop', city: 'Oran' },
      unverifiedBarber.idToken,
      'PERMISSION_DENIED',
    );

    await expectFunctionError(
      'createShop',
      { name: 'Not Allowed', city: 'Oran' },
      customer.idToken,
      'PERMISSION_DENIED',
    );
    await expectFunctionError('createShop', { name: 'No Auth', city: 'Oran' }, undefined, 'UNAUTHENTICATED');

    const shop = await callFunction(
      'createShop',
      { name: 'BARBERLY Emulator Shop', city: 'Oran', phone: '+213551234567' },
      barber.idToken,
    );
    assert.equal(typeof shop.shopId, 'string');
    assert.ok(shop.shopId.length > 0);
    assert.equal(shop.shopName, 'BARBERLY Emulator Shop');
    const createdShopData = (await db.doc(`shops/${shop.shopId}`).get()).data();
    assert.equal(createdShopData?.subscriptionStatus, 'trial');
    assert.equal(createdShopData?.plan, 'free');
    assert.equal(createdShopData?.subscriptionPlan, 'free');
    assert.ok(createdShopData?.trialStartedAt instanceof Timestamp);
    assert.ok(createdShopData?.trialEndsAt instanceof Timestamp);
    assert.ok(createdShopData.trialEndsAt.toMillis() > Date.now() + 13 * 86400000);
    assert.ok(createdShopData.trialEndsAt.toMillis() <= Date.now() + 14 * 86400000 + 5000);
    await db.doc(`shops/${shop.shopId}`).update({ subscriptionStatus: 'free' });
    await expectFunctionError(
      'createWalkInReservation',
      { shopId: shop.shopId, customerName: 'Free Bypass Guest', customerPhone: '' },
      barber.idToken,
      'FAILED_PRECONDITION',
    );
    await db.doc(`shops/${shop.shopId}`).update({
      subscriptionStatus: 'active', plan: 'free',
    });
    await expectFunctionError(
      'createWalkInReservation',
      { shopId: shop.shopId, customerName: 'Free Plan Bypass Guest', customerPhone: '' },
      barber.idToken,
      'FAILED_PRECONDITION',
    );
    await db.doc(`shops/${shop.shopId}`).update({
      subscriptionStatus: 'trial', plan: 'free',
    });

    const invitation = await callFunction(
      'createInvitation',
      { shopId: shop.shopId },
      barber.idToken,
    );
    assert.equal(typeof invitation.token, 'string');
    assert.ok(invitation.expiresAtMillis > Date.now());

    await expectFunctionError(
      'createInvitation',
      { shopId: shop.shopId },
      customer.idToken,
      'PERMISSION_DENIED',
    );

    const joined = await callFunction('joinShop', { token: invitation.token }, customer.idToken);
    assert.equal(joined.shopId, shop.shopId);
    assert.equal(joined.shopName, 'BARBERLY Emulator Shop');
    const joinedProfile = await db.doc(`profiles/${customer.uid}`).get();
    assert.equal(joinedProfile.data()?.shopId, shop.shopId);
    const membership = await db.doc(`shops/${shop.shopId}/members/${customer.uid}`).get();
    assert.equal(membership.data()?.role, 'customer');

    await expectFunctionError(
      'joinShop',
      { token: invitation.token },
      secondCustomer.idToken,
      'ALREADY_EXISTS',
    );

    const foreignShopId = `foreign-${randomBytes(6).toString('hex')}`;
    await db.doc(`shops/${foreignShopId}`).set({
      ownerId: barber.uid,
      name: 'Foreign Shop',
      city: 'Oran',
      phone: '',
      status: 'open',
      queueCapacity: 25,
      averageServiceMinutes: 20,
    });
    await db.doc(`shops/${foreignShopId}/members/${customer.uid}`).set({
      uid: customer.uid,
      role: 'customer',
    });
    await db.doc(`shops/${foreignShopId}/meta/queue`).set({
      sequence: 0,
      activeCount: 0,
    });
    await expectFunctionError(
      'createReservation',
      { shopId: foreignShopId },
      customer.idToken,
      'PERMISSION_DENIED',
    );

    const queueMetaRef = db.doc(`shops/${shop.shopId}/meta/queue`);
    for (const corruptState of [
      { activeCount: null },
      { activeCount: -1 },
      { activeCount: 0.5 },
      { activeCount: 26 },
      { sequence: null },
      { sequence: -1 },
      { sequence: 0.5 },
    ]) {
      await queueMetaRef.update(corruptState);
      await expectFunctionError(
        'createReservation',
        { shopId: shop.shopId },
        customer.idToken,
        'FAILED_PRECONDITION',
      );
      await queueMetaRef.update({ activeCount: 0, sequence: 0 });
    }

    const concurrentBookings = await Promise.allSettled([
      callFunction('createReservation', { shopId: shop.shopId }, customer.idToken),
      callFunction('createReservation', { shopId: shop.shopId }, customer.idToken),
    ]);
    const successfulBookings = concurrentBookings.filter((item) => item.status === 'fulfilled');
    const rejectedBookings = concurrentBookings.filter((item) => item.status === 'rejected');
    assert.equal(successfulBookings.length, 1, JSON.stringify(concurrentBookings));
    assert.equal(rejectedBookings.length, 1, JSON.stringify(concurrentBookings));
    assert.equal(rejectedBookings[0].reason.status, 'ALREADY_EXISTS');

    const reservation = successfulBookings[0].value;
    assert.equal(reservation.queueNumber, 1);
    assert.equal(reservation.estimatedWaitMinutes, 0);
    const reservationRef = db.doc(`shops/${shop.shopId}/reservations/${reservation.reservationId}`);
    const activeRef = db.doc(`activeReservations/${customer.uid}`);
    const publicQueueRef = db.doc(`shops/${shop.shopId}/publicQueue/${reservation.reservationId}`);
    assert.equal((await queueMetaRef.get()).data()?.activeCount, 1);
    assert.equal((await activeRef.get()).data()?.reservationId, reservation.reservationId);
    const initialPublicQueue = (await publicQueueRef.get()).data();
    assert.equal(initialPublicQueue?.queueNumber, 1);
    assert.equal(initialPublicQueue?.status, 'waiting');
    assert.deepEqual(Object.keys(initialPublicQueue ?? {}).sort(), ['queueNumber', 'status', 'updatedAt']);

    await expectFunctionError(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'called' },
      expiredCustomer.idToken,
      'PERMISSION_DENIED',
    );
    await expectFunctionError(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'completed' },
      barber.idToken,
      'FAILED_PRECONDITION',
    );

    await callFunction(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'called' },
      barber.idToken,
    );
    assert.equal((await publicQueueRef.get()).data()?.status, 'called');
    await callFunction(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'serving' },
      barber.idToken,
    );
    assert.equal((await publicQueueRef.get()).data()?.status, 'serving');

    await expectFunctionError(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'cancelled' },
      customer.idToken,
      'FAILED_PRECONDITION',
    );
    // Corrupt counters and sequence values must never be coerced or decremented.
    for (const corruptState of [
      { activeCount: 0 },
      { activeCount: null },
      { activeCount: -1 },
      { activeCount: 0.5 },
      { activeCount: '1' },
      { activeCount: 26 },
      { sequence: null },
      { sequence: -1 },
      { sequence: 0.5 },
    ]) {
      await queueMetaRef.update(corruptState);
      await expectFunctionError(
        'transitionReservation',
        { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'completed' },
        barber.idToken,
        'FAILED_PRECONDITION',
      );
      assert.equal((await reservationRef.get()).data()?.status, 'serving');
      assert.equal((await activeRef.get()).exists, true);
    }
    await queueMetaRef.update({ activeCount: 1, sequence: 1 });

    await activeRef.delete();
    await expectFunctionError(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'completed' },
      barber.idToken,
      'FAILED_PRECONDITION',
    );
    assert.equal((await reservationRef.get()).data()?.status, 'serving');
    assert.equal((await queueMetaRef.get()).data()?.activeCount, 1);

    await activeRef.set({
      shopId: shop.shopId,
      reservationId: 'different-reservation',
      customerId: customer.uid,
    });
    await expectFunctionError(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'completed' },
      barber.idToken,
      'FAILED_PRECONDITION',
    );
    assert.equal((await reservationRef.get()).data()?.status, 'serving');
    assert.equal((await queueMetaRef.get()).data()?.activeCount, 1);

    await activeRef.set({
      shopId: shop.shopId,
      reservationId: reservation.reservationId,
      customerId: customer.uid,
      createdAt: FieldValue.serverTimestamp(),
    });
    await callFunction(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: reservation.reservationId, status: 'completed' },
      barber.idToken,
    );
    assert.equal((await reservationRef.get()).data()?.status, 'completed');
    assert.equal((await activeRef.get()).exists, false);
    assert.equal((await publicQueueRef.get()).exists, false);
    assert.equal((await queueMetaRef.get()).data()?.activeCount, 0);

    await queueMetaRef.update({ activeCount: -1 });
    await expectFunctionError(
      'createWalkInReservation',
      { shopId: shop.shopId, customerName: 'Corrupt Queue Guest', customerPhone: '' },
      barber.idToken,
      'FAILED_PRECONDITION',
    );
    await queueMetaRef.update({ activeCount: 0 });

    const walkIn = await callFunction(
      'createWalkInReservation',
      { shopId: shop.shopId, customerName: 'Walk-in Guest', customerPhone: '' },
      barber.idToken,
    );
    const walkInPublicQueueRef = db.doc(
      `shops/${shop.shopId}/publicQueue/${walkIn.reservationId}`,
    );
    assert.equal((await walkInPublicQueueRef.get()).data()?.status, 'waiting');
    await callFunction(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: walkIn.reservationId, status: 'called' },
      barber.idToken,
    );
    assert.equal((await walkInPublicQueueRef.get()).data()?.status, 'called');
    await callFunction(
      'transitionReservation',
      { shopId: shop.shopId, reservationId: walkIn.reservationId, status: 'skipped' },
      barber.idToken,
    );
    assert.equal((await walkInPublicQueueRef.get()).exists, false);
    assert.equal((await queueMetaRef.get()).data()?.activeCount, 0);

    const secondInvitation = await callFunction(
      'createInvitation',
      { shopId: shop.shopId },
      barber.idToken,
    );
    await callFunction('joinShop', { token: secondInvitation.token }, secondCustomer.idToken);
    const secondReservation = await callFunction(
      'createReservation',
      { shopId: shop.shopId },
      secondCustomer.idToken,
    );
    const secondReservationRef = db.doc(
      `shops/${shop.shopId}/reservations/${secondReservation.reservationId}`,
    );
    const secondActiveRef = db.doc(`activeReservations/${secondCustomer.uid}`);
    assert.equal((await queueMetaRef.get()).data()?.activeCount, 1);
    await callFunction(
      'transitionReservation',
      {
        shopId: shop.shopId,
        reservationId: secondReservation.reservationId,
        status: 'cancelled',
      },
      secondCustomer.idToken,
    );
    assert.equal((await secondReservationRef.get()).data()?.status, 'cancelled');
    assert.equal((await secondActiveRef.get()).exists, false);
    assert.equal((await db.doc(
      `shops/${shop.shopId}/publicQueue/${secondReservation.reservationId}`,
    ).get()).exists, false);
    assert.equal((await queueMetaRef.get()).data()?.activeCount, 0);
    await expectFunctionError(
      'transitionReservation',
      {
        shopId: shop.shopId,
        reservationId: secondReservation.reservationId,
        status: 'cancelled',
      },
      secondCustomer.idToken,
      'FAILED_PRECONDITION',
    );

    await expectFunctionError(
      'createWalkInReservation',
      { shopId: shop.shopId, customerName: 'Unauthorized Guest' },
      customer.idToken,
      'PERMISSION_DENIED',
    );
    await expectFunctionError(
      'setShopStatus',
      { shopId: shop.shopId, status: 'closed' },
      customer.idToken,
      'PERMISSION_DENIED',
    );

    await callFunction('setShopStatus', { shopId: shop.shopId, status: 'closed' }, barber.idToken);
    await expectFunctionError(
      'createReservation',
      { shopId: shop.shopId },
      customer.idToken,
      'FAILED_PRECONDITION',
    );
    await callFunction('setShopStatus', { shopId: shop.shopId, status: 'open' }, barber.idToken);

    // Privileged Functions must re-check membership inside the transaction.
    await db.doc(`shops/${shop.shopId}/members/${barber.uid}`).delete();
    await expectFunctionError(
      'createInvitation',
      { shopId: shop.shopId },
      barber.idToken,
      'PERMISSION_DENIED',
    );
    await expectFunctionError(
      'createWalkInReservation',
      { shopId: shop.shopId, customerName: 'Revoked Staff Guest', customerPhone: '' },
      barber.idToken,
      'PERMISSION_DENIED',
    );
    await expectFunctionError(
      'setShopStatus',
      { shopId: shop.shopId, status: 'closed' },
      barber.idToken,
      'PERMISSION_DENIED',
    );
    assert.equal((await db.doc(`shops/${shop.shopId}`).get()).data()?.status, 'open');

    const expiredToken = `expired-${randomBytes(12).toString('hex')}`;
    const expiredHash = createHash('sha256').update(expiredToken).digest('hex');
    await db.doc(`invitations/${expiredHash}`).set({
      shopId: shop.shopId,
      createdBy: barber.uid,
      createdAt: Timestamp.now(),
      expiresAt: Timestamp.fromMillis(Date.now() - 1000),
      used: false,
    });
    await expectFunctionError(
      'joinShop',
      { token: expiredToken },
      expiredCustomer.idToken,
      'DEADLINE_EXCEEDED',
    );

    await expectFunctionError(
      'joinShop',
      { token: 'nonexistent-invitation-token' },
      expiredCustomer.idToken,
      'NOT_FOUND',
    );
  } finally {
    await Promise.all(createdUsers.map((uid) => auth.deleteUser(uid).catch(() => undefined)));
    await app.delete();
  }
});
