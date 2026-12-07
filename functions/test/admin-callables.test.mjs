import { strict as assert } from 'node:assert';
import { randomBytes } from 'node:crypto';
import { test } from 'node:test';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';

const projectId = 'demo-barberly-rules';
const region = 'europe-west1';
const authHost = process.env.FIREBASE_AUTH_EMULATOR_HOST ?? '127.0.0.1:9099';
const functionsHost = process.env.FUNCTIONS_EMULATOR_HOST ?? '127.0.0.1:5001';
process.env.GCLOUD_PROJECT = projectId;
process.env.FIREBASE_AUTH_EMULATOR_HOST = authHost;
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8080';
const app = initializeApp({ projectId }, 'barberly-admin-callable-tests');
const auth = getAuth(app);
const db = getFirestore(app);
const created = [];

async function identity(prefix) {
  const uid = prefix + '-' + randomBytes(5).toString('hex');
  await auth.createUser({ uid, email: uid + '@example.com', emailVerified: true });
  created.push(uid);
  const token = await auth.createCustomToken(uid);
  const response = await fetch('http://' + authHost + '/identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=emulator-api-key', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ token, returnSecureToken: true }),
  });
  const body = await response.json();
  assert.equal(response.ok, true, JSON.stringify(body));
  return { uid, idToken: body.idToken };
}

async function call(name, data, token) {
  const response = await fetch('http://' + functionsHost + '/' + projectId + '/' + region + '/' + name, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: 'Bearer ' + token } : {}) },
    body: JSON.stringify({ data }),
  });
  const body = await response.json();
  if (body.error) {
    const error = new Error(body.error.message || name + ' failed');
    error.status = body.error.status;
    throw error;
  }
  assert.equal(response.status, 200, JSON.stringify(body));
  return body.result ?? body.data;
}

async function rejects(name, data, token, status) {
  await assert.rejects(call(name, data, token), (error) => {
    assert.equal(error.status, status);
    return true;
  });
}

test('platform owner actions are protected and preserve queue invariants', async () => {
  try {
    const owner = await identity('platform-owner');
    const outsider = await identity('platform-outsider');
    const barber = await identity('platform-barber');
    const customer = await identity('platform-customer');
    await db.doc('admins/' + owner.uid).set({ role: 'owner' });
    await db.doc('profiles/' + barber.uid).set({ uid: barber.uid, role: 'barber', displayName: 'Barber' });
    await db.doc('profiles/' + customer.uid).set({ uid: customer.uid, role: 'customer', displayName: 'Customer' });

    const shopId = 'admin-shop-' + randomBytes(4).toString('hex');
    await db.doc('shops/' + shopId).set({
      ownerId: barber.uid, name: 'Test Shop', city: 'Oran', phone: '',
      status: 'open', queueCapacity: 10, averageServiceMinutes: 20,
    });
    await db.doc('shops/' + shopId + '/meta/queue').set({ sequence: 1, activeCount: 1 });
    await db.doc('shops/' + shopId + '/members/' + barber.uid).set({ uid: barber.uid, role: 'owner' });
    const reservationId = 'reservation-' + randomBytes(4).toString('hex');
    await db.doc('shops/' + shopId + '/reservations/' + reservationId).set({
      shopId, customerId: customer.uid, customerName: 'Customer', queueNumber: 1, status: 'waiting',
    });
    await db.doc('shops/' + shopId + '/publicQueue/' + reservationId).set({ queueNumber: 1, status: 'waiting' });
    await db.doc('activeReservations/' + customer.uid).set({ shopId, reservationId, customerId: customer.uid });

    await rejects('adminUpdateShop', { shopId, status: 'closed' }, outsider.idToken, 'PERMISSION_DENIED');
    await call('adminUpdateShop', { shopId, name: 'Updated Shop', city: 'Algiers', status: 'closed', queueCapacity: 5 }, owner.idToken);
    const shop = (await db.doc('shops/' + shopId).get()).data();
    assert.equal(shop.name, 'Updated Shop');
    assert.equal(shop.status, 'closed');
    assert.equal(shop.queueCapacity, 5);
    await rejects('adminUpdateShop', { shopId, queueCapacity: 0 }, owner.idToken, 'INVALID_ARGUMENT');

    await rejects('adminUpdateSubscription', {
      shopId, plan: 'free', status: 'active',
      subscriptionEndsAtMillis: Date.now() + 30 * 86400000,
    }, owner.idToken, 'INVALID_ARGUMENT');
    await rejects('adminUpdateSubscription', {
      shopId, plan: 'monthly', status: 'trial',
      trialEndsAtMillis: Date.now() - 1000,
    }, owner.idToken, 'INVALID_ARGUMENT');
    await rejects('adminUpdateSubscription', {
      shopId, plan: 'yearly', status: 'active',
      subscriptionEndsAtMillis: Date.now() - 1000,
    }, owner.idToken, 'INVALID_ARGUMENT');
    await call('adminUpdateSubscription', {
      shopId, plan: 'monthly', status: 'trial',
      trialEndsAtMillis: Date.now() + 7 * 86400000,
      subscriptionEndsAtMillis: Date.now() + 30 * 86400000,
    }, owner.idToken);
    assert.equal((await db.doc('shops/' + shopId).get()).data().subscriptionStatus, 'trial');
    await call('adminUpdateSubscription', { shopId, plan: 'monthly', status: 'expired' }, owner.idToken);
    await call('adminUpdateShop', { shopId, status: 'open' }, owner.idToken);
    await rejects('createWalkInReservation', {
      shopId, customerName: 'Blocked Guest', customerPhone: '',
    }, barber.idToken, 'FAILED_PRECONDITION');
    await call('adminUpdateSubscription', {
      shopId, plan: 'monthly', status: 'active',
      subscriptionEndsAtMillis: Date.now() + 30 * 86400000,
    }, owner.idToken);
    const walkIn = await call('createWalkInReservation', {
      shopId, customerName: 'Active Subscriber Guest', customerPhone: '',
    }, barber.idToken);
    await call('adminTransitionReservation', { shopId, reservationId: walkIn.reservationId, status: 'called' }, owner.idToken);
    await call('adminTransitionReservation', { shopId, reservationId: walkIn.reservationId, status: 'skipped' }, owner.idToken);

    await call('adminTransitionReservation', { shopId, reservationId, status: 'called' }, owner.idToken);
    await call('adminTransitionReservation', { shopId, reservationId, status: 'serving' }, owner.idToken);
    await call('adminTransitionReservation', { shopId, reservationId, status: 'completed' }, owner.idToken);
    assert.equal((await db.doc('shops/' + shopId + '/reservations/' + reservationId).get()).data().status, 'completed');
    assert.equal((await db.doc('shops/' + shopId + '/meta/queue').get()).data().activeCount, 0);
    assert.equal((await db.doc('activeReservations/' + customer.uid).get()).exists, false);

    await call('adminUpdateAccountProfile', { uid: barber.uid, displayName: 'Updated Barber', phoneNumber: '+213551234567' }, owner.idToken);
    assert.equal((await db.doc('profiles/' + barber.uid).get()).data().displayName, 'Updated Barber');
    await call('adminSetAccountStatus', { uid: barber.uid, suspended: true }, owner.idToken);
    assert.equal((await auth.getUser(barber.uid)).disabled, false);
    assert.equal((await db.doc('profiles/' + barber.uid).get()).data().platformStatus, 'suspended');
    await call('adminSetAccountStatus', { uid: barber.uid, suspended: false }, owner.idToken);
    assert.equal((await auth.getUser(barber.uid)).disabled, false);
    assert.equal((await db.doc('profiles/' + barber.uid).get()).data().platformStatus, 'active');
    const logs = await db.collection('adminAuditLogs').where('actorUid', '==', owner.uid).get();
    assert.ok(logs.size >= 4);
    const auditPage = await call('adminListAuditLogs', { limit: 20 }, owner.idToken);
    assert.ok(Array.isArray(auditPage.logs));
    assert.ok(auditPage.logs.some((entry) => entry.actorUid === owner.uid));
    await rejects('adminListAuditLogs', { limit: 20 }, outsider.idToken, 'PERMISSION_DENIED');
    await rejects('adminListAuditLogs', { limit: 101 }, owner.idToken, 'INVALID_ARGUMENT');
  } finally {
    await Promise.all(created.map((uid) => auth.deleteUser(uid).catch(() => undefined)));
    await app.delete();
  }
});
