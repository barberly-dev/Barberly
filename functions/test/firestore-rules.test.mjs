import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test, before, after, beforeEach } from 'node:test';
import { fileURLToPath } from 'node:url';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  collection,
  query,
  where,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  setDoc,
  updateDoc,
  serverTimestamp,
  Timestamp,
  runTransaction,
} from 'firebase/firestore';

const projectId = 'demo-barberly-rules';
const rulesPath = fileURLToPath(new URL('../../firebase/firestore.rules', import.meta.url));
let testEnv;

before(async () => {
  const rules = await readFile(rulesPath, 'utf8');
  testEnv = await initializeTestEnvironment({
    projectId,
    firestore: { rules },
  });
});

after(async () => {
  await testEnv?.cleanup();
});

beforeEach(async () => {
  await testEnv.clearFirestore();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'shops/shop-a'), { ownerId: 'barber-1', name: 'Shop A', ...activeTrialFields() });
    await setDoc(doc(db, 'shops/shop-a/members/barber-1'), { uid: 'barber-1', role: 'owner' });
    await setDoc(doc(db, 'shops/shop-a/members/customer-1'), { uid: 'customer-1', role: 'customer' });
    await setDoc(doc(db, 'shops/shop-a/reservations/res-customer-1'), {
      shopId: 'shop-a', customerId: 'customer-1', status: 'waiting',
    });
    await setDoc(doc(db, 'shops/shop-a/reservations/res-customer-2'), {
      shopId: 'shop-a', customerId: 'customer-2', status: 'waiting',
    });
    await setDoc(doc(db, 'activeReservations/customer-1'), {
      shopId: 'shop-a', reservationId: 'res-customer-1', customerId: 'customer-1',
    });
    await setDoc(doc(db, 'invitations/private-token'), { shopId: 'shop-a', used: false });
  });
});

function signedIn(uid) {
  return testEnv.authenticatedContext(uid, {
    email: `${uid}@example.com`,
    email_verified: true,
  }).firestore();
}

function signedInUnverified(uid) {
  return testEnv.authenticatedContext(uid, {
    email: `${uid}@example.com`,
    email_verified: false,
  }).firestore();
}

async function platformOwner() {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'admins/platform-owner'), { role: 'owner' });
  });
  return signedIn('platform-owner');
}

function profile(uid, phoneNumber = '+213551234567') {
  return {
    uid,
    displayName: 'Test User',
    email: `${uid}@example.com`,
    phoneNumber,
    role: 'customer',
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };
}

function activeTrialFields() {
  return {
    subscriptionStatus: 'trial',
    plan: 'free',
    trialStartedAt: Timestamp.fromMillis(Date.now() - 60_000),
  };
}

test('a user can create and update only their own limited profile fields', async () => {
  const alice = signedIn('alice');
  await assertSucceeds(setDoc(doc(alice, 'profiles/alice'), profile('alice')));
  await assertSucceeds(updateDoc(doc(alice, 'profiles/alice'), {
    displayName: 'Alice Updated',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(setDoc(doc(alice, 'profiles/bob'), profile('bob')));
  await assertFails(updateDoc(doc(alice, 'profiles/alice'), { role: 'barber' }));
  await assertFails(getDoc(doc(alice, 'profiles/bob')));
  const unverified = signedInUnverified('unverified');
  await assertSucceeds(setDoc(doc(unverified, 'profiles/unverified'), profile('unverified')));
});

test('phone-and-password accounts can create profiles without exposing their internal login alias', async () => {
  const phoneAccount = testEnv.authenticatedContext('phone-password-user', {
    email: 'phone_213551234567@phone.barberly.invalid',
    email_verified: false,
  }).firestore();
  await assertSucceeds(setDoc(doc(phoneAccount, 'profiles/phone-password-user'), {
    ...profile('phone-password-user'),
    email: null,
  }));
  await assertSucceeds(updateDoc(doc(phoneAccount, 'profiles/phone-password-user'), {
    displayName: 'Updated Phone User',
    email: null,
    updatedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(phoneAccount, 'profiles/phone-password-user'), {
    email: 'someone@example.com',
    updatedAt: serverTimestamp(),
  }));
});

test('shop documents are readable only by current members', async () => {
  await assertSucceeds(getDoc(doc(signedIn('customer-1'), 'shops/shop-a')));
  await assertFails(getDoc(doc(signedIn('outsider'), 'shops/shop-a')));
  await assertFails(getDocs(collection(signedIn('outsider'), 'shops')));
});



test('platform owner can publish announcements and recipients are role-scoped', async () => {
  const owner = await platformOwner();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'profiles/barber-recipient'), {
      uid: 'barber-recipient', role: 'barber',
    });
    await setDoc(doc(context.firestore(), 'profiles/customer-recipient'), {
      uid: 'customer-recipient', role: 'customer',
    });
  });
  const announcement = doc(owner, 'platformAnnouncements/notice-1');
  await assertSucceeds(setDoc(announcement, {
    title: 'تحديث جديد',
    body: 'تم نشر تحسينات جديدة في BARBERLY.',
    audience: 'barbers',
    active: true,
    createdAt: serverTimestamp(),
    createdBy: 'platform-owner',
  }));
  await assertSucceeds(getDoc(doc(signedIn('barber-recipient'), 'platformAnnouncements/notice-1')));
  await assertFails(getDoc(doc(signedIn('customer-recipient'), 'platformAnnouncements/notice-1')));
});

test('announcement read receipts persist per recipient and obey announcement audience rules', async () => {
  const barberId = 'announcement-barber-reader';
  const customerId = 'announcement-customer-reader';
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `profiles/${barberId}`), {
      uid: barberId, role: 'barber',
    });
    await setDoc(doc(admin, `profiles/${customerId}`), {
      uid: customerId, role: 'customer',
    });
    await setDoc(doc(admin, 'platformAnnouncements/barbers-only'), {
      title: 'Barber notice', body: 'For barbers only.',
      audience: 'barbers', active: true,
    });
    await setDoc(doc(admin, 'platformAnnouncements/everyone'), {
      title: 'All notice', body: 'For everyone.',
      audience: 'all', active: true,
    });
  });

  const barber = signedIn(barberId);
  const customer = signedIn(customerId);
  const barberReceipt = doc(
    barber,
    `announcementInbox/${barberId}/items/barbers-only`,
  );
  const customerReceipt = doc(
    customer,
    `announcementInbox/${customerId}/items/everyone`,
  );

  await assertSucceeds(setDoc(barberReceipt, {
    announcementId: 'barbers-only',
    readAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(barberReceipt));
  await assertSucceeds(setDoc(customerReceipt, {
    announcementId: 'everyone',
    readAt: serverTimestamp(),
  }));
  await assertFails(setDoc(
    doc(customer, `announcementInbox/${customerId}/items/barbers-only`),
    { announcementId: 'barbers-only', readAt: serverTimestamp() },
  ));
  await assertFails(getDoc(doc(
    customer,
    `announcementInbox/${barberId}/items/barbers-only`,
  )));
  await assertFails(updateDoc(barberReceipt, {
    unexpectedField: 'not allowed',
    readAt: serverTimestamp(),
  }));
  await assertFails(deleteDoc(barberReceipt));
});

test('customers cannot publish platform announcements and anonymous users cannot read them', async () => {
  const customer = signedIn('customer-recipient');
  await assertFails(setDoc(doc(customer, 'platformAnnouncements/forged'), {
    title: 'إعلان مزيف', body: 'محتوى', audience: 'all',
    active: true, createdAt: serverTimestamp(), createdBy: 'customer-recipient',
  }));
  await assertFails(getDoc(doc(testEnv.unauthenticatedContext().firestore(), 'platformAnnouncements/notice-1')));
});

test('platform owner can archive and restore a shop without deleting its history', async () => {
  const owner = await platformOwner();
  const shopRef = doc(owner, 'shops/shop-a');
  const archiveLog = doc(owner, 'adminAuditLogs/shop-archive');
  await assertSucceeds(runTransaction(owner, async (tx) => {
    const snapshot = await tx.get(shopRef);
    tx.update(shopRef, {
      platformStatus: 'deleted',
      status: 'closed',
      updatedBy: 'platform-owner',
      updatedAt: serverTimestamp(),
    });
    tx.set(archiveLog, {
      action: 'shop.archive',
      targetType: 'shop',
      targetId: 'shop-a',
      actorUid: 'platform-owner',
      createdAt: serverTimestamp(),
      before: { status: snapshot.data().status ?? 'closed' },
      after: { platformStatus: 'deleted', status: 'closed' },
    });
  }));
  await assertSucceeds(getDoc(shopRef));
  await assertFails(getDoc(doc(signedIn('customer-1'), 'shops/shop-a')));
  await assertSucceeds(getDoc(doc(signedIn('customer-1'), 'shops/shop-a/reservations/res-customer-1')));

  await assertSucceeds(runTransaction(owner, async (tx) => {
    const snapshot = await tx.get(shopRef);
    tx.update(shopRef, {
      platformStatus: 'active',
      status: 'closed',
      updatedBy: 'platform-owner',
      updatedAt: serverTimestamp(),
    });
    tx.set(doc(owner, 'adminAuditLogs/shop-restore'), {
      action: 'shop.restore',
      targetType: 'shop',
      targetId: 'shop-a',
      actorUid: 'platform-owner',
      createdAt: serverTimestamp(),
      before: { platformStatus: snapshot.data().platformStatus },
      after: { platformStatus: 'active', status: 'closed' },
    });
  }));
  await assertSucceeds(getDoc(doc(signedIn('customer-1'), 'shops/shop-a')));
});

test('platform owner can remove a profile from platform access while preserving the record', async () => {
  const owner = await platformOwner();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'profiles/customer-1'), {
      ...profile('customer-1'),
      shopId: 'shop-a',
      platformStatus: 'active',
    });
  });
  await assertSucceeds(runTransaction(owner, async (tx) => {
    const profileRef = doc(owner, 'profiles/customer-1');
    const snapshot = await tx.get(profileRef);
    tx.update(profileRef, {
      platformStatus: 'deleted',
      updatedAt: serverTimestamp(),
    });
    tx.set(doc(owner, 'adminAuditLogs/account-delete'), {
      action: 'account.delete',
      targetType: 'account',
      targetId: 'customer-1',
      actorUid: 'platform-owner',
      createdAt: serverTimestamp(),
      before: { platformStatus: snapshot.data().platformStatus },
      after: { platformStatus: 'deleted' },
    });
  }));
  await assertSucceeds(getDoc(doc(signedIn('customer-1'), 'profiles/customer-1')));
  await assertFails(updateDoc(doc(signedIn('customer-1'), 'profiles/customer-1'), {
    displayName: 'Should Be Blocked',
    updatedAt: serverTimestamp(),
  }));
  await assertFails(getDoc(doc(signedIn('customer-1'), 'shops/shop-a')));
  await assertSucceeds(getDoc(doc(owner, 'profiles/customer-1')));
});

test('customers can read only their own reservation; only staff can list the queue', async () => {
  const customer = signedIn('customer-1');
  const barber = signedIn('barber-1');
  await assertSucceeds(getDoc(doc(customer, 'shops/shop-a/reservations/res-customer-1')));
  await assertFails(getDoc(doc(customer, 'shops/shop-a/reservations/res-customer-2')));
  await assertFails(getDocs(collection(customer, 'shops/shop-a/reservations')));
  await assertSucceeds(getDocs(collection(barber, 'shops/shop-a/reservations')));
});

test('customers can query only their own private reservation history', async () => {
  const customer = signedIn('customer-1');
  const ownHistory = query(
    collection(customer, 'shops/shop-a/reservations'),
    where('customerId', '==', 'customer-1'),
  );
  const otherHistory = query(
    collection(customer, 'shops/shop-a/reservations'),
    where('customerId', '==', 'customer-2'),
  );
  await assertSucceeds(getDocs(ownHistory));
  await assertFails(getDocs(otherHistory));
});

test('a customer can rate only their own completed reservation once; same-shop members can read ratings', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, 'profiles/customer-1'), {
      ...profile('customer-1'),
      shopId: 'shop-a',
    });
    await updateDoc(doc(admin, 'shops/shop-a/reservations/res-customer-1'), {
      status: 'completed',
    });
    await setDoc(doc(admin, 'shops/shop-a/members/customer-2'), {
      uid: 'customer-2',
      role: 'customer',
    });
  });

  const customer = signedIn('customer-1');
  const shopRef = doc(customer, 'shops/shop-a');
  const reservationRef = doc(customer, 'shops/shop-a/reservations/res-customer-1');
  const reviewRef = doc(customer, 'shops/shop-a/reviews/res-customer-1');

  await assertSucceeds(runTransaction(customer, async (tx) => {
    const shop = await tx.get(shopRef);
    const reservation = await tx.get(reservationRef);
    const existing = await tx.get(reviewRef);
    assert.equal(reservation.data().customerId, 'customer-1');
    assert.equal(reservation.data().status, 'completed');
    assert.equal(existing.exists(), false);
    const count = shop.data().ratingCount ?? 0;
    const total = shop.data().ratingTotal ?? 0;
    tx.set(reviewRef, {
      reservationId: 'res-customer-1',
      customerId: 'customer-1',
      rating: 5,
      createdAt: serverTimestamp(),
    });
    tx.update(shopRef, {
      ratingCount: count + 1,
      ratingTotal: total + 5,
      lastRatedReservationId: 'res-customer-1',
      updatedAt: serverTimestamp(),
    });
  }));

  await assertFails(setDoc(reviewRef, {
    reservationId: 'res-customer-1',
    customerId: 'customer-1',
    rating: 4,
    createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(
    signedIn('customer-2'),
    'shops/shop-a/reviews/res-customer-1',
  )));
  await assertFails(getDoc(doc(
    signedIn('outsider'),
    'shops/shop-a/reviews/res-customer-1',
  )));
  await assertFails(setDoc(doc(
    signedIn('customer-2'),
    'shops/shop-a/reviews/res-customer-2',
  ), {
    reservationId: 'res-customer-2',
    customerId: 'customer-2',
    rating: 5,
    createdAt: serverTimestamp(),
  }));
});

test('clients cannot mutate trusted shop, membership, reservation or queue records', async () => {
  const customer = signedIn('customer-1');
  const barber = signedIn('barber-1');

  await assertFails(updateDoc(doc(customer, 'shops/shop-a'), { status: 'closed' }));
  await assertFails(setDoc(doc(customer, 'shops/shop-a/members/forged-owner'), {
    uid: 'forged-owner',
    role: 'owner',
  }));
  await assertFails(updateDoc(
    doc(customer, 'shops/shop-a/reservations/res-customer-1'),
    { status: 'completed' },
  ));
  await assertFails(setDoc(doc(barber, 'shops/shop-a/reservations/forged'), {
    shopId: 'shop-a',
    customerId: 'barber-1',
    status: 'waiting',
  }));
  await assertFails(setDoc(doc(customer, 'activeReservations/customer-1'), {
    shopId: 'shop-a',
    reservationId: 'forged',
    customerId: 'customer-1',
  }));
});

test('active reservation reads and private invitations remain protected', async () => {
  await assertSucceeds(getDoc(doc(signedIn('customer-1'), 'activeReservations/customer-1')));
  await assertFails(getDoc(doc(signedIn('outsider'), 'activeReservations/customer-1')));
  await assertSucceeds(getDoc(doc(signedIn('barber-1'), 'activeReservations/customer-1')));
  await assertFails(getDoc(doc(signedIn('customer-1'), 'invitations/private-token')));
  await assertFails(setDoc(doc(signedIn('customer-1'), 'invitations/forged'), { shopId: 'shop-a' }));
});


test('Spark client can create a shop only as an atomic owner setup', async () => {
  const db = signedIn('barber-2');
  await assertSucceeds(setDoc(doc(db, 'profiles/barber-2'), {
    ...profile('barber-2'),
    role: 'barber',
  }));
  const shopRef = doc(collection(db, 'shops'));
  const memberRef = doc(db, `shops/${shopRef.id}/members/barber-2`);
  const metaRef = doc(db, `shops/${shopRef.id}/meta/queue`);
  const profileRef = doc(db, 'profiles/barber-2');

  await assertSucceeds(runTransaction(db, async (tx) => {
    const current = await tx.get(profileRef);
    if (!current.exists()) throw new Error('profile missing');
    tx.set(shopRef, {
      ownerId: 'barber-2',
      name: 'Atomic Shop',
      city: 'Oran',
      phone: '',
      status: 'open',
      subscriptionStatus: 'trial',
      plan: 'free',
      trialStartedAt: serverTimestamp(),
      queueCapacity: 25,
      averageServiceMinutes: 20,
      ratingCount: 0,
      ratingTotal: 0,
      lastRatedReservationId: null,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    tx.set(memberRef, {
      uid: 'barber-2',
      role: 'owner',
      displayName: 'Test User',
      joinedAt: serverTimestamp(),
    });
    tx.set(metaRef, {
      sequence: 0,
      activeCount: 0,
      updatedAt: serverTimestamp(),
    });
    tx.update(profileRef, {
      shopId: shopRef.id,
      shopName: 'Atomic Shop',
      updatedAt: serverTimestamp(),
    });
  }));
  await assertSucceeds(getDoc(doc(db, `shops/${shopRef.id}`)));
});

test('expired shop trials reject both remote and walk-in queue entries', async () => {
  const customerId = 'expired-trial-customer';
  const barberId = 'expired-trial-barber';
  const shopId = 'expired-trial-shop';
  const customer = signedIn(customerId);
  const barber = signedIn(barberId);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `profiles/${customerId}`), {
      ...profile(customerId), shopId, shopName: 'Expired Trial Shop',
    });
    await setDoc(doc(admin, `profiles/${barberId}`), {
      ...profile(barberId), role: 'barber',
    });
    await setDoc(doc(admin, `shops/${shopId}`), {
      ownerId: barberId,
      name: 'Expired Trial Shop',
      status: 'open',
      subscriptionStatus: 'trial',
      plan: 'free',
      trialStartedAt: Timestamp.fromMillis(Date.now() - 15 * 24 * 60 * 60 * 1000),
      queueCapacity: 25,
      averageServiceMinutes: 20,
    });
    await setDoc(doc(admin, `shops/${shopId}/members/${barberId}`), {
      uid: barberId, role: 'owner',
    });
    await setDoc(doc(admin, `shops/${shopId}/members/${customerId}`), {
      uid: customerId, role: 'customer',
    });
    await setDoc(doc(admin, `shops/${shopId}/meta/queue`), {
      sequence: 0, activeCount: 0,
    });
  });

  const remoteReservation = doc(collection(customer, `shops/${shopId}/reservations`));
  const remoteActive = doc(customer, `activeReservations/${customerId}`);
  const remoteQueue = doc(customer, `shops/${shopId}/publicQueue/${remoteReservation.id}`);
  const remoteMeta = doc(customer, `shops/${shopId}/meta/queue`);
  await assertFails(runTransaction(customer, async (tx) => {
    await tx.get(doc(customer, `profiles/${customerId}`));
    await tx.get(doc(customer, `shops/${shopId}/members/${customerId}`));
    await tx.get(doc(customer, `shops/${shopId}`));
    await tx.get(remoteActive);
    await tx.get(remoteMeta);
    tx.set(remoteReservation, {
      shopId, customerId, customerName: 'Test User', customerPhone: '+213551234567',
      queueNumber: 1, status: 'waiting', source: 'remote',
      estimatedWaitMinutes: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    tx.set(remoteActive, {
      shopId, reservationId: remoteReservation.id, customerId, createdAt: serverTimestamp(),
    });
    tx.set(remoteQueue, { queueNumber: 1, status: 'waiting', updatedAt: serverTimestamp() });
    tx.update(remoteMeta, { sequence: 1, activeCount: 1, lastReservationId: remoteReservation.id });
  }));

  const walkInReservation = doc(collection(barber, `shops/${shopId}/reservations`));
  const walkInQueue = doc(barber, `shops/${shopId}/publicQueue/${walkInReservation.id}`);
  const walkInMeta = doc(barber, `shops/${shopId}/meta/queue`);
  await assertFails(runTransaction(barber, async (tx) => {
    await tx.get(doc(barber, `shops/${shopId}/members/${barberId}`));
    await tx.get(doc(barber, `shops/${shopId}`));
    await tx.get(walkInMeta);
    tx.set(walkInReservation, {
      shopId, customerId: null, customerName: 'Walk-in', customerPhone: '',
      queueNumber: 1, status: 'waiting', source: 'walk_in',
      estimatedWaitMinutes: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    tx.set(walkInQueue, { queueNumber: 1, status: 'waiting', updatedAt: serverTimestamp() });
    tx.update(walkInMeta, { sequence: 1, activeCount: 1, lastReservationId: walkInReservation.id });
  }));
});

test('permanent free status cannot bypass subscription checks', async () => {
  const customerId = 'free-status-customer';
  const barberId = 'free-status-barber';
  const shopId = 'free-status-shop';
  const customer = signedIn(customerId);
  const barber = signedIn(barberId);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `profiles/${customerId}`), {
      ...profile(customerId), shopId, shopName: 'Free Status Shop',
    });
    await setDoc(doc(admin, `profiles/${barberId}`), {
      ...profile(barberId), role: 'barber',
    });
    await setDoc(doc(admin, `shops/${shopId}`), {
      ownerId: barberId,
      name: 'Free Status Shop',
      status: 'open',
      subscriptionStatus: 'free',
      plan: 'free',
            queueCapacity: 25,
      averageServiceMinutes: 20,
    });
    await setDoc(doc(admin, `shops/${shopId}/members/${barberId}`), {
      uid: barberId, role: 'owner',
    });
    await setDoc(doc(admin, `shops/${shopId}/members/${customerId}`), {
      uid: customerId, role: 'customer',
    });
    await setDoc(doc(admin, `shops/${shopId}/meta/queue`), {
      sequence: 0, activeCount: 0,
    });
  });

  const remoteReservation = doc(collection(customer, `shops/${shopId}/reservations`));
  const remoteActive = doc(customer, `activeReservations/${customerId}`);
  const remoteQueue = doc(customer, `shops/${shopId}/publicQueue/${remoteReservation.id}`);
  const remoteMeta = doc(customer, `shops/${shopId}/meta/queue`);
  await assertFails(runTransaction(customer, async (tx) => {
    await tx.get(doc(customer, `profiles/${customerId}`));
    await tx.get(doc(customer, `shops/${shopId}/members/${customerId}`));
    await tx.get(doc(customer, `shops/${shopId}`));
    await tx.get(remoteActive);
    await tx.get(remoteMeta);
    tx.set(remoteReservation, {
      shopId, customerId, customerName: 'Test User', customerPhone: '+213551234567',
      queueNumber: 1, status: 'waiting', source: 'remote',
      estimatedWaitMinutes: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    tx.set(remoteActive, {
      shopId, reservationId: remoteReservation.id, customerId, createdAt: serverTimestamp(),
    });
    tx.set(remoteQueue, { queueNumber: 1, status: 'waiting', updatedAt: serverTimestamp() });
    tx.update(remoteMeta, { sequence: 1, activeCount: 1, lastReservationId: remoteReservation.id });
  }));

  const walkInReservation = doc(collection(barber, `shops/${shopId}/reservations`));
  const walkInQueue = doc(barber, `shops/${shopId}/publicQueue/${walkInReservation.id}`);
  const walkInMeta = doc(barber, `shops/${shopId}/meta/queue`);
  await assertFails(runTransaction(barber, async (tx) => {
    await tx.get(doc(barber, `shops/${shopId}/members/${barberId}`));
    await tx.get(doc(barber, `shops/${shopId}`));
    await tx.get(walkInMeta);
    tx.set(walkInReservation, {
      shopId, customerId: null, customerName: 'Walk-in', customerPhone: '',
      queueNumber: 1, status: 'waiting', source: 'walk_in',
      estimatedWaitMinutes: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    tx.set(walkInQueue, { queueNumber: 1, status: 'waiting', updatedAt: serverTimestamp() });
    tx.update(walkInMeta, { sequence: 1, activeCount: 1, lastReservationId: walkInReservation.id });
  }));
});

test('a customer cannot reserve in a shop different from their profile link', async () => {
  const customerId = 'customer-multi-shop';
  const customer = signedIn(customerId);
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `profiles/${customerId}`), {
      ...profile(customerId),
      shopId: 'shop-a',
      shopName: 'Shop A',
    });
    await setDoc(doc(admin, 'shops/shop-b'), {
      ownerId: 'barber-b',
      name: 'Shop B',
      status: 'open',
      ...activeTrialFields(),
      queueCapacity: 25,
    });
    await setDoc(doc(admin, `shops/shop-b/members/${customerId}`), {
      uid: customerId,
      role: 'customer',
    });
    await setDoc(doc(admin, 'shops/shop-b/meta/queue'), {
      sequence: 0,
      activeCount: 0,
      updatedAt: serverTimestamp(),
    });
  });

  const reservationRef = doc(collection(customer, 'shops/shop-b/reservations'));
  const activeRef = doc(customer, `activeReservations/${customerId}`);
  const queueRef = doc(customer, 'shops/shop-b/meta/queue');

  await assertFails(runTransaction(customer, async (tx) => {
    const profileSnap = await tx.get(doc(customer, `profiles/${customerId}`));
    const memberSnap = await tx.get(doc(customer, `shops/shop-b/members/${customerId}`));
    const shopSnap = await tx.get(doc(customer, 'shops/shop-b'));
    const activeSnap = await tx.get(activeRef);
    const queueSnap = await tx.get(queueRef);
    if (!profileSnap.exists() || !memberSnap.exists() || !shopSnap.exists()
        || activeSnap.exists() || !queueSnap.exists()) {
      throw new Error('reservation precondition failed');
    }
    tx.set(reservationRef, {
      shopId: 'shop-b',
      customerId,
      customerName: 'Test User',
      customerPhone: '+213551234567',
      queueNumber: 1,
      status: 'waiting',
      source: 'remote',
      estimatedWaitMinutes: 0,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    tx.set(activeRef, {
      shopId: 'shop-b',
      reservationId: reservationRef.id,
      customerId,
      createdAt: serverTimestamp(),
    });
    tx.update(queueRef, {
      sequence: 1,
      activeCount: 1,
      lastReservationId: reservationRef.id,
      updatedAt: serverTimestamp(),
    });
  }));
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const stored = await getDoc(doc(
      context.firestore(),
      `shops/shop-b/reservations/${reservationRef.id}`,
    ));
    if (stored.exists()) throw new Error('cross-shop reservation was written');
  });
});

test('private invitation can be redeemed once and then reserve/cancel atomically', async () => {
  const barber = signedIn('barber-invite');
  const customer = signedIn('customer-invite');
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, 'profiles/barber-invite'), {
      ...profile('barber-invite'),
      role: 'barber',
    });
    await setDoc(doc(admin, 'profiles/customer-invite'), profile('customer-invite'));
  });

  const shopRef = doc(collection(barber, 'shops'));
  const memberRef = doc(barber, `shops/${shopRef.id}/members/barber-invite`);
  const metaRef = doc(barber, `shops/${shopRef.id}/meta/queue`);
  const barberProfile = doc(barber, 'profiles/barber-invite');
  await assertSucceeds(runTransaction(barber, async (tx) => {
    await tx.get(barberProfile);
    tx.set(shopRef, {
      ownerId: 'barber-invite',
      name: 'Invite Shop',
      city: 'Oran',
      phone: '',
      status: 'open',
      subscriptionStatus: 'trial',
      plan: 'free',
      trialStartedAt: serverTimestamp(),
      queueCapacity: 25,
      averageServiceMinutes: 20,
      ratingCount: 0,
      ratingTotal: 0,
      lastRatedReservationId: null,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    tx.set(memberRef, { uid: 'barber-invite', role: 'owner', displayName: 'Barber' });
    tx.set(metaRef, { sequence: 0, activeCount: 0, updatedAt: serverTimestamp() });
    tx.update(barberProfile, { shopId: shopRef.id, shopName: 'Invite Shop', updatedAt: serverTimestamp() });
  }));

  const token = 'private-random-invitation-token-0123456789';
  const inviteRef = doc(barber, `shops/${shopRef.id}/invitations/${token}`);
  const customerProfile = doc(customer, 'profiles/customer-invite');
  const customerMember = doc(customer, `shops/${shopRef.id}/members/customer-invite`);
  const customerInviteRef = doc(customer, `shops/${shopRef.id}/invitations/${token}`);

  // A client-supplied expiry is rejected; the document is created from server time.
  await assertFails(setDoc(
    doc(barber, `shops/${shopRef.id}/invitations/forged-expiry`),
    {
      shopId: shopRef.id,
      shopName: 'Invite Shop',
      createdBy: 'barber-invite',
      createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 60 * 60 * 1000),
      used: false,
    },
  ));
  await assertSucceeds(setDoc(inviteRef, {
    shopId: shopRef.id,
    shopName: 'Invite Shop',
    createdBy: 'barber-invite',
    createdAt: serverTimestamp(),
    used: false,
  }));
  const createdInvitation = await getDoc(inviteRef);
  const createdAt = createdInvitation.data()?.createdAt;
  assert.ok(createdAt instanceof Timestamp);
  await assertFails(getDoc(customerInviteRef));
  const expiresAt = new Timestamp(
    createdAt.seconds + 15 * 60,
    createdAt.nanoseconds,
  );
  await assertSucceeds(updateDoc(inviteRef, { expiresAt }));
  await assertFails(updateDoc(inviteRef, {
    expiresAt: Timestamp.fromMillis(expiresAt.toMillis() + 60 * 1000),
  }));
  await assertSucceeds(getDoc(customerInviteRef));
  await assertSucceeds(runTransaction(customer, async (tx) => {
    const profileSnap = await tx.get(customerProfile);
    const inviteSnap = await tx.get(customerInviteRef);
    if (!profileSnap.exists() || !inviteSnap.exists()) throw new Error('missing');
    tx.set(customerMember, {
      uid: 'customer-invite',
      role: 'customer',
      displayName: 'Test User',
      invitationId: token,
      joinedAt: serverTimestamp(),
    });
    tx.update(customerInviteRef, { used: true, usedBy: 'customer-invite', usedAt: serverTimestamp() });
    tx.update(customerProfile, {
      shopId: shopRef.id,
      shopName: 'Invite Shop',
      updatedAt: serverTimestamp(),
    });
  }));
  await assertSucceeds(getDoc(doc(customer, `shops/${shopRef.id}`)));
  await assertFails(getDoc(customerInviteRef));

  const reservationRef = doc(collection(customer, `shops/${shopRef.id}/reservations`));
  const activeRef = doc(customer, 'activeReservations/customer-invite');
  const queueRef = doc(customer, `shops/${shopRef.id}/meta/queue`);
  const reserveCustomer = () => runTransaction(customer, async (tx) => {
    const p = await tx.get(customerProfile);
    const m = await tx.get(customerMember);
    const s = await tx.get(doc(customer, `shops/${shopRef.id}`));
    const a = await tx.get(activeRef);
    const q = await tx.get(queueRef);
    if (!p.exists() || !m.exists() || !s.exists() || a.exists() || !q.exists()) {
      throw new Error('reservation precondition failed');
    }
    tx.set(reservationRef, {
      shopId: shopRef.id,
      customerId: 'customer-invite',
      customerName: 'Test User',
      customerPhone: '+213551234567',
      queueNumber: 1,
      status: 'waiting',
      source: 'remote',
      estimatedWaitMinutes: 0,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    tx.set(activeRef, {
      shopId: shopRef.id,
      reservationId: reservationRef.id,
      customerId: 'customer-invite',
      createdAt: serverTimestamp(),
    });
    tx.update(queueRef, {
      sequence: 1,
      activeCount: 1,
      lastReservationId: reservationRef.id,
      updatedAt: serverTimestamp(),
    });
  });
  const corruptQueueStates = [
    { sequence: -1, activeCount: 0 },
    { sequence: 0.5, activeCount: 0 },
    { sequence: 0, activeCount: -1 },
    { sequence: 0, activeCount: 0.5 },
  ];
  for (const corruptState of corruptQueueStates) {
    await testEnv.withSecurityRulesDisabled(async (context) => {
      await updateDoc(doc(context.firestore(), `shops/${shopRef.id}/meta/queue`), corruptState);
    });
    await assertFails(reserveCustomer());
  }
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await updateDoc(doc(context.firestore(), `shops/${shopRef.id}/meta/queue`), {
      sequence: 0,
      activeCount: 0,
      updatedAt: serverTimestamp(),
    });
  });
  await assertSucceeds(reserveCustomer());
  await assertSucceeds(getDoc(reservationRef));

  // Reusing an existing waiting reservation must not increment the queue twice.
  await assertFails(runTransaction(customer, async (tx) => {
    const queue = await tx.get(queueRef);
    if (!queue.exists()) throw new Error('missing queue state');
    tx.update(queueRef, {
      sequence: 2,
      activeCount: 2,
      lastReservationId: reservationRef.id,
      updatedAt: serverTimestamp(),
    });
  }));
  const queueAfterReplay = await getDoc(queueRef);
  assert.equal(queueAfterReplay.data()?.sequence, 1);
  assert.equal(queueAfterReplay.data()?.activeCount, 1);

  await assertSucceeds(runTransaction(customer, async (tx) => {
    const reservation = await tx.get(reservationRef);
    const active = await tx.get(activeRef);
    const queue = await tx.get(queueRef);
    if (!reservation.exists() || !active.exists() || !queue.exists()) throw new Error('missing');
    tx.update(reservationRef, {
      status: 'cancelled',
      updatedBy: 'customer-invite',
      updatedAt: serverTimestamp(),
    });
    tx.delete(activeRef);
    tx.update(queueRef, {
      activeCount: 0,
      lastTransitionReservationId: reservationRef.id,
      updatedAt: serverTimestamp(),
    });
  }));
  const activeAfterCancel = await getDoc(activeRef);
  if (activeAfterCancel.exists()) throw new Error('active reservation was not deleted');
});

test('staff must delete the matching active reservation when completing a customer queue entry', async () => {
  const staff = signedIn('barber-1');
  const reservationRef = doc(staff, 'shops/shop-a/reservations/res-customer-1');
  const activeRef = doc(staff, 'activeReservations/customer-1');
  const queueRef = doc(staff, 'shops/shop-a/meta/queue');

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await updateDoc(doc(admin, 'shops/shop-a/reservations/res-customer-1'), {
      status: 'serving',
    });
    await setDoc(doc(admin, 'shops/shop-a/meta/queue'), {
      sequence: 1,
      activeCount: 1,
      lastReservationId: 'res-customer-1',
    });
  });

  await assertFails(runTransaction(staff, async (tx) => {
    const reservation = await tx.get(reservationRef);
    const queue = await tx.get(queueRef);
    if (!reservation.exists() || !queue.exists()) throw new Error('missing queue state');
    tx.update(reservationRef, {
      status: 'completed',
      updatedBy: 'barber-1',
      updatedAt: serverTimestamp(),
      completedAt: serverTimestamp(),
    });
    tx.update(queueRef, {
      activeCount: 0,
      lastTransitionReservationId: 'res-customer-1',
      updatedAt: serverTimestamp(),
    });
  }));

  await assertSucceeds(runTransaction(staff, async (tx) => {
    const reservation = await tx.get(reservationRef);
    const active = await tx.get(activeRef);
    const queue = await tx.get(queueRef);
    if (!reservation.exists() || !active.exists() || !queue.exists()) {
      throw new Error('missing active reservation state');
    }
    tx.update(reservationRef, {
      status: 'completed',
      updatedBy: 'barber-1',
      updatedAt: serverTimestamp(),
      completedAt: serverTimestamp(),
    });
    tx.delete(activeRef);
    tx.update(queueRef, {
      activeCount: 0,
      lastTransitionReservationId: 'res-customer-1',
      updatedAt: serverTimestamp(),
    });
  }));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const active = await getDoc(doc(context.firestore(), 'activeReservations/customer-1'));
    if (active.exists()) throw new Error('active reservation pointer was not removed');
  });
});


test('terminal transitions reject missing or mismatched active reservation pointers', async () => {
  const staff = signedIn('barber-1');
  const reservationRef = doc(staff, 'shops/shop-a/reservations/res-customer-1');
  const activeRef = doc(staff, 'activeReservations/customer-1');
  const queueRef = doc(staff, 'shops/shop-a/meta/queue');

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await updateDoc(doc(admin, 'shops/shop-a/reservations/res-customer-1'), {
      status: 'serving',
    });
    await setDoc(doc(admin, 'shops/shop-a/meta/queue'), {
      sequence: 1,
      activeCount: 1,
      lastReservationId: 'res-customer-1',
    });
    await deleteDoc(doc(admin, 'activeReservations/customer-1'));
  });

  await assertFails(runTransaction(staff, async (tx) => {
    const reservation = await tx.get(reservationRef);
    const queue = await tx.get(queueRef);
    if (!reservation.exists() || !queue.exists()) throw new Error('missing queue state');
    tx.update(reservationRef, {
      status: 'completed',
      updatedBy: 'barber-1',
      updatedAt: serverTimestamp(),
      completedAt: serverTimestamp(),
    });
    tx.update(queueRef, {
      activeCount: 0,
      lastTransitionReservationId: 'res-customer-1',
      updatedAt: serverTimestamp(),
    });
  }));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'activeReservations/customer-1'), {
      shopId: 'shop-a',
      reservationId: 'different-reservation',
      customerId: 'customer-1',
    });
  });

  await assertFails(runTransaction(staff, async (tx) => {
    const reservation = await tx.get(reservationRef);
    const active = await tx.get(activeRef);
    const queue = await tx.get(queueRef);
    if (!reservation.exists() || !active.exists() || !queue.exists()) {
      throw new Error('missing queue state');
    }
    tx.update(reservationRef, {
      status: 'completed',
      updatedBy: 'barber-1',
      updatedAt: serverTimestamp(),
      completedAt: serverTimestamp(),
    });
    tx.delete(activeRef);
    tx.update(queueRef, {
      activeCount: 0,
      lastTransitionReservationId: 'res-customer-1',
      updatedAt: serverTimestamp(),
    });
  }));

  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'activeReservations/customer-1'), {
      shopId: 'shop-a',
      reservationId: 'res-customer-1',
      customerId: 'customer-1',
    });
  });

  await assertSucceeds(runTransaction(staff, async (tx) => {
    const reservation = await tx.get(reservationRef);
    const active = await tx.get(activeRef);
    const queue = await tx.get(queueRef);
    if (!reservation.exists() || !active.exists() || !queue.exists()) {
      throw new Error('missing matching active reservation state');
    }
    tx.update(reservationRef, {
      status: 'completed',
      updatedBy: 'barber-1',
      updatedAt: serverTimestamp(),
      completedAt: serverTimestamp(),
    });
    tx.delete(activeRef);
    tx.update(queueRef, {
      activeCount: 0,
      lastTransitionReservationId: 'res-customer-1',
      updatedAt: serverTimestamp(),
    });
  }));
});


test('customers cannot exceed the configured queue capacity through direct Firestore writes', async () => {
  const customerId = 'capacity-customer-2';
  const shopId = 'capacity-shop';
  const customer = signedIn(customerId);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `shops/${shopId}`), {
      ownerId: 'capacity-barber',
      name: 'Capacity Shop',
      city: 'Oran',
      status: 'open',
      ...activeTrialFields(),
      queueCapacity: 1,
      averageServiceMinutes: 20,
    });
    await setDoc(doc(admin, `shops/${shopId}/members/${customerId}`), {
      uid: customerId,
      role: 'customer',
    });
    await setDoc(doc(admin, 'profiles/' + customerId), profile(customerId));
    await setDoc(doc(admin, `shops/${shopId}/meta/queue`), {
      sequence: 1,
      activeCount: 1,
    });
    await setDoc(doc(admin, `shops/${shopId}/reservations/capacity-first`), {
      shopId,
      customerId: 'capacity-customer-1',
      status: 'waiting',
    });
    await setDoc(doc(admin, 'activeReservations/capacity-customer-1'), {
      shopId,
      reservationId: 'capacity-first',
      customerId: 'capacity-customer-1',
    });
  });

  const profileRef = doc(customer, `profiles/${customerId}`);
  const memberRef = doc(customer, `shops/${shopId}/members/${customerId}`);
  const shopRef = doc(customer, `shops/${shopId}`);
  const activeRef = doc(customer, `activeReservations/${customerId}`);
  const queueRef = doc(customer, `shops/${shopId}/meta/queue`);
  const reservationRef = doc(collection(customer, `shops/${shopId}/reservations`));

  await assertFails(runTransaction(customer, async (tx) => {
    const profileSnap = await tx.get(profileRef);
    const memberSnap = await tx.get(memberRef);
    const shopSnap = await tx.get(shopRef);
    const activeSnap = await tx.get(activeRef);
    const queueSnap = await tx.get(queueRef);
    if (!profileSnap.exists() || !memberSnap.exists() || !shopSnap.exists() ||
        activeSnap.exists() || !queueSnap.exists()) {
      throw new Error('reservation precondition failed');
    }

    tx.set(reservationRef, {
      shopId,
      customerId,
      customerName: 'Test User',
      customerPhone: '+213551234567',
      queueNumber: 2,
      status: 'waiting',
      source: 'remote',
      estimatedWaitMinutes: 20,
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    tx.set(activeRef, {
      shopId,
      reservationId: reservationRef.id,
      customerId,
      createdAt: serverTimestamp(),
    });
    tx.update(queueRef, {
      sequence: 2,
      activeCount: 2,
      lastReservationId: reservationRef.id,
      updatedAt: serverTimestamp(),
    });
  }));
});


test('expired and already-used private invitations cannot be read', async () => {
  const customerId = 'invitation-state-customer';
  const customer = signedIn(customerId);
  const shopId = 'invitation-state-shop';

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `profiles/${customerId}`), profile(customerId));
    await setDoc(doc(admin, `shops/${shopId}`), { ownerId: 'barber-state', name: 'State Shop' });
    await setDoc(doc(admin, `shops/${shopId}/invitations/expired-token`), {
      shopId,
      used: false,
      expiresAt: Timestamp.fromMillis(Date.now() - 60_000),
    });
    await setDoc(doc(admin, `shops/${shopId}/invitations/used-token`), {
      shopId,
      used: true,
      expiresAt: Timestamp.fromMillis(Date.now() + 10 * 60_000),
    });
  });

  await assertFails(getDoc(doc(customer, `shops/${shopId}/invitations/expired-token`)));
  await assertFails(getDoc(doc(customer, `shops/${shopId}/invitations/used-token`)));
});

test('a customer already linked to a shop cannot redeem another shop invitation through direct writes', async () => {
  const customerId = 'already-linked-customer';
  const targetShopId = 'second-shop';
  const token = 'second-shop-private-token-0123456789';
  const customer = signedIn(customerId);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `profiles/${customerId}`), {
      ...profile(customerId),
      shopId: 'first-shop',
      shopName: 'First Shop',
    });
    await setDoc(doc(admin, 'shops/first-shop'), { ownerId: 'first-owner', name: 'First Shop' });
    await setDoc(doc(admin, `shops/first-shop/members/${customerId}`), {
      uid: customerId,
      role: 'customer',
      invitationId: 'original-invitation',
    });
    await setDoc(doc(admin, `shops/${targetShopId}`), {
      ownerId: 'second-owner',
      name: 'Second Shop',
    });
    await setDoc(doc(admin, `shops/${targetShopId}/invitations/${token}`), {
      shopId: targetShopId,
      shopName: 'Second Shop',
      createdBy: 'second-owner',
      createdAt: Timestamp.fromMillis(Date.now() - 1_000),
      expiresAt: Timestamp.fromMillis(Date.now() + 10 * 60_000),
      used: false,
    });
  });

  const profileRef = doc(customer, `profiles/${customerId}`);
  const memberRef = doc(customer, `shops/${targetShopId}/members/${customerId}`);
  const invitationRef = doc(customer, `shops/${targetShopId}/invitations/${token}`);

  await assertFails(runTransaction(customer, async (tx) => {
    const currentProfile = await tx.get(profileRef);
    if (!currentProfile.exists()) throw new Error('missing customer profile');
    tx.set(memberRef, {
      uid: customerId,
      role: 'customer',
      displayName: 'Test User',
      invitationId: token,
      joinedAt: serverTimestamp(),
    });
    tx.update(invitationRef, {
      used: true,
      usedBy: customerId,
      usedAt: serverTimestamp(),
    });
    tx.update(profileRef, {
      shopId: targetShopId,
      shopName: 'Second Shop',
      updatedAt: serverTimestamp(),
    });
  }));
});


test('authenticated users can read BARBERLY update metadata but cannot publish it', async () => {
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'appUpdates/barber'), {
      enabled: true,
      version: '1.1.0',
    });
  });

  const customer = signedIn('update-reader');
  await assertSucceeds(getDoc(doc(customer, 'appUpdates/barber')));
  await assertFails(setDoc(doc(customer, 'appUpdates/customer'), {
    enabled: true,
    version: '9.9.9',
  }));
  await assertFails(getDocs(collection(customer, 'appUpdates')));

  const unverified = signedInUnverified('unverified-update-reader');
  await assertSucceeds(getDoc(doc(unverified, 'appUpdates/barber')));

  const anonymous = testEnv.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(anonymous, 'appUpdates/barber')));
});

test('terminal queue transitions cannot decrement an already empty queue', async () => {
  const staff = signedIn('zero-count-barber');
  const shopId = 'zero-count-shop';
  const reservationId = 'zero-count-walk-in';
  const reservationRef = doc(staff, `shops/${shopId}/reservations/${reservationId}`);
  const queueRef = doc(staff, `shops/${shopId}/meta/queue`);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `shops/${shopId}`), {
      ownerId: 'zero-count-barber',
      name: 'Zero Count Shop',
      status: 'open',
      queueCapacity: 25,
    });
    await setDoc(doc(admin, `shops/${shopId}/members/zero-count-barber`), {
      uid: 'zero-count-barber',
      role: 'owner',
    });
    await setDoc(doc(admin, `shops/${shopId}/reservations/${reservationId}`), {
      shopId,
      customerId: null,
      status: 'waiting',
      queueNumber: 1,
    });
    await setDoc(doc(admin, `shops/${shopId}/meta/queue`), {
      sequence: 1,
      activeCount: 0,
    });
  });

  await assertFails(runTransaction(staff, async (tx) => {
    const reservation = await tx.get(reservationRef);
    const queue = await tx.get(queueRef);
    if (!reservation.exists() || !queue.exists()) throw new Error('missing queue state');
    tx.update(reservationRef, {
      status: 'skipped',
      updatedBy: 'zero-count-barber',
      updatedAt: serverTimestamp(),
    });
    tx.update(queueRef, {
      activeCount: -1,
      lastTransitionReservationId: reservationId,
      updatedAt: serverTimestamp(),
    });
  }));
});


test('customers cannot create an active pointer to a reservation whose shop data does not match', async () => {
  const customerId = 'cross-shop-pointer-customer';
  const customer = signedIn(customerId);
  const shopId = 'pointer-shop';
  const reservationId = 'mismatched-shop-reservation';

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    await setDoc(doc(admin, `profiles/${customerId}`), {
      ...profile(customerId),
      shopId,
    });
    await setDoc(doc(admin, `shops/${shopId}`), {
      ownerId: 'pointer-shop-owner',
      name: 'Pointer Shop',
    });
    await setDoc(doc(admin, `shops/${shopId}/members/${customerId}`), {
      uid: customerId,
      role: 'customer',
    });
    await setDoc(doc(admin, `shops/${shopId}/reservations/${reservationId}`), {
      shopId: 'different-shop',
      customerId,
      queueNumber: 1,
      status: 'waiting',
    });
  });

  await assertFails(setDoc(doc(customer, `activeReservations/${customerId}`), {
    shopId,
    reservationId,
    customerId,
    createdAt: serverTimestamp(),
  }));
});


test('expired private invitations cannot be read or redeemed by customers', async () => {
  const customerId = 'expired-invite-customer';
  const shopId = 'expired-invite-shop';
  const token = 'expired-private-token-0123456789';
  const customer = signedIn(customerId);
  const invitationRef = doc(customer, `shops/${shopId}/invitations/${token}`);

  await testEnv.withSecurityRulesDisabled(async (context) => {
    const admin = context.firestore();
    const now = Date.now();
    await setDoc(doc(admin, `profiles/${customerId}`), profile(customerId));
    await setDoc(doc(admin, `shops/${shopId}`), {
      ownerId: 'expired-invite-owner',
      name: 'Expired Invite Shop',
      city: 'Oran',
      status: 'open',
      queueCapacity: 25,
      averageServiceMinutes: 20,
    });
    await setDoc(doc(admin, `shops/${shopId}/invitations/${token}`), {
      shopId,
      shopName: 'Expired Invite Shop',
      createdBy: 'expired-invite-owner',
      createdAt: Timestamp.fromMillis(now - 16 * 60 * 1000),
      expiresAt: Timestamp.fromMillis(now - 1000),
      used: false,
    });
  });

  await assertFails(getDoc(invitationRef));
  await assertFails(runTransaction(customer, async (tx) => {
    const profileSnap = await tx.get(doc(customer, `profiles/${customerId}`));
    const inviteSnap = await tx.get(invitationRef);
    if (!profileSnap.exists() || !inviteSnap.exists()) {
      throw new Error('expired invitation should not be redeemable');
    }
  }));
});

test('platform owner can update approved records and append immutable audit logs', async () => {
  const owner = await platformOwner();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'profiles/customer-profile'), {
      uid: 'customer-profile',
      displayName: 'Customer Profile',
      email: 'customer-profile@example.com',
      phoneNumber: '+213551234567',
      role: 'customer',
    });
  });

  await assertSucceeds(updateDoc(doc(owner, 'shops/shop-a'), {
    name: 'Updated Shop',
    updatedAt: serverTimestamp(),
    updatedBy: 'platform-owner',
  }));
  await assertFails(updateDoc(doc(owner, 'shops/shop-a'), {
    plan: 'free',
    subscriptionStatus: 'free',
    updatedAt: serverTimestamp(),
    updatedBy: 'platform-owner',
  }));
  await assertFails(updateDoc(doc(owner, 'shops/shop-a'), {
    plan: 'free',
    subscriptionStatus: 'active',
    subscriptionEndsAt: Timestamp.fromMillis(Date.now() + 30 * 86400000),
    updatedAt: serverTimestamp(),
    updatedBy: 'platform-owner',
  }));
  await assertSucceeds(updateDoc(doc(owner, 'profiles/customer-profile'), {
    platformStatus: 'suspended',
    updatedAt: serverTimestamp(),
  }));
  const auditRef = doc(owner, 'adminAuditLogs/audit-1');
  await assertSucceeds(setDoc(auditRef, {
    action: 'account.suspend',
    targetType: 'account',
    targetId: 'customer-profile',
    actorUid: 'platform-owner',
    createdAt: serverTimestamp(),
    before: { platformStatus: 'active' },
    after: { platformStatus: 'suspended' },
  }));
  await assertSucceeds(getDoc(auditRef));
  await assertFails(updateDoc(auditRef, { targetId: 'changed' }));
  await assertFails(deleteDoc(auditRef));
});

test('suspended users can read their own profile but cannot use shop or queue data', async () => {
  const customer = signedIn('customer-1');
  await testEnv.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), 'profiles/customer-1'), {
      uid: 'customer-1',
      displayName: 'Suspended Customer',
      email: 'customer-1@example.com',
      phoneNumber: '+213551234567',
      role: 'customer',
      platformStatus: 'suspended',
    });
  });
  await assertSucceeds(getDoc(doc(customer, 'profiles/customer-1')));
  await assertFails(getDoc(doc(customer, 'shops/shop-a')));
  await assertFails(getDoc(doc(customer, 'shops/shop-a/reservations/res-customer-1')));
  await assertFails(getDoc(doc(customer, 'activeReservations/customer-1')));
});

test('platform owner can atomically complete a terminal queue transition with matching pointers', async () => {
  const owner = await platformOwner();
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    await updateDoc(doc(adminDb, 'shops/shop-a/reservations/res-customer-1'), {
      queueNumber: 5,
      source: 'remote',
    });
    await setDoc(doc(adminDb, 'shops/shop-a/meta/queue'), {
      sequence: 5,
      activeCount: 1,
    });
    await setDoc(doc(adminDb, 'shops/shop-a/publicQueue/res-customer-1'), {
      queueNumber: 5,
      status: 'waiting',
    });
  });

  await runTransaction(owner, async (tx) => {
    const reservationRef = doc(owner, 'shops/shop-a/reservations/res-customer-1');
    const metaRef = doc(owner, 'shops/shop-a/meta/queue');
    const publicQueueRef = doc(owner, 'shops/shop-a/publicQueue/res-customer-1');
    const activeRef = doc(owner, 'activeReservations/customer-1');
    const auditRef = doc(owner, 'adminAuditLogs/queue-transition');
    const reservation = await tx.get(reservationRef);
    const meta = await tx.get(metaRef);
    const active = await tx.get(activeRef);
    assert.equal(reservation.data().status, 'waiting');
    assert.equal(meta.data().activeCount, 1);
    assert.equal(active.data().reservationId, 'res-customer-1');
    tx.update(reservationRef, {
      status: 'cancelled',
      updatedBy: 'platform-owner',
      updatedAt: serverTimestamp(),
    });
    tx.delete(publicQueueRef);
    tx.delete(activeRef);
    tx.update(metaRef, {
      activeCount: 0,
      lastTransitionReservationId: 'res-customer-1',
      updatedAt: serverTimestamp(),
    });
    tx.set(auditRef, {
      action: 'reservation.transition',
      targetType: 'reservation',
      targetId: 'shop-a/res-customer-1',
      actorUid: 'platform-owner',
      createdAt: serverTimestamp(),
      before: { status: 'waiting', queueNumber: 5 },
      after: { status: 'cancelled', queueNumber: 5 },
    });
  });

  await assertSucceeds(getDoc(doc(owner, 'shops/shop-a/reservations/res-customer-1')));
  await assertSucceeds(getDoc(doc(owner, 'shops/shop-a/meta/queue')));
  await assertFails(getDoc(doc(owner, 'shops/shop-a/publicQueue/res-customer-1')));
  await assertSucceeds(getDoc(doc(owner, 'adminAuditLogs/queue-transition')));
  await testEnv.withSecurityRulesDisabled(async (context) => {
    const adminDb = context.firestore();
    assert.equal((await getDoc(doc(adminDb, 'shops/shop-a/meta/queue'))).data().activeCount, 0);
    assert.equal((await getDoc(doc(adminDb, 'shops/shop-a/reservations/res-customer-1'))).data().status, 'cancelled');
    assert.equal((await getDoc(doc(adminDb, 'activeReservations/customer-1'))).exists(), false);
    assert.equal((await getDoc(doc(adminDb, 'shops/shop-a/publicQueue/res-customer-1'))).exists(), false);
  });
});
