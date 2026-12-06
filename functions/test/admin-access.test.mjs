import { readFile } from 'node:fs/promises';
import { test, before, after, beforeEach } from 'node:test';
import { fileURLToPath } from 'node:url';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { collection, collectionGroup, doc, getDoc, getDocs, setDoc, updateDoc } from 'firebase/firestore';

const projectId = 'demo-barberly-rules';
const rulesPath = fileURLToPath(new URL('../../firebase/firestore.rules', import.meta.url));
let env;

before(async () => {
  const rules = await readFile(rulesPath, 'utf8');
  env = await initializeTestEnvironment({ projectId, firestore: { rules } });
});
after(async () => env?.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'admins/owner'), { role: 'owner' });
    await setDoc(doc(db, 'admins/other'), { role: 'owner' });
    await setDoc(doc(db, 'profiles/customer'), { uid: 'customer', role: 'customer' });
    await setDoc(doc(db, 'shops/shop-a'), { ownerId: 'barber', name: 'Shop A' });
    await setDoc(doc(db, 'shops/shop-a/members/barber'), { uid: 'barber', role: 'owner' });
    await setDoc(doc(db, 'shops/shop-a/members/customer'), { uid: 'customer', role: 'customer' });
    await setDoc(doc(db, 'shops/shop-a/invitations/private'), { shopId: 'shop-a', used: false });
    await setDoc(doc(db, 'shops/shop-a/meta/queue'), { sequence: 1, activeCount: 1 });
    await setDoc(doc(db, 'shops/shop-a/publicQueue/r1'), { queueNumber: 1, status: 'waiting' });
    await setDoc(doc(db, 'shops/shop-a/reservations/r1'), { shopId: 'shop-a', customerId: 'customer', status: 'waiting' });
    await setDoc(doc(db, 'activeReservations/customer'), { shopId: 'shop-a', reservationId: 'r1', customerId: 'customer' });
  });
});
const signed = (uid) => env.authenticatedContext(uid, {
  email: uid + '@example.com', email_verified: true,
}).firestore();

test('provisioned owner can read only the dashboard datasets', async () => {
  const db = signed('owner');
  await assertSucceeds(getDoc(doc(db, 'admins/owner')));
  await assertFails(getDoc(doc(db, 'admins/other')));
  await assertFails(getDocs(collection(db, 'admins')));
  await assertSucceeds(getDocs(collection(db, 'profiles')));
  await assertSucceeds(getDoc(doc(db, 'profiles/customer')));
  await assertSucceeds(getDocs(collection(db, 'shops')));
  await assertSucceeds(getDoc(doc(db, 'shops/shop-a')));
  await assertSucceeds(getDocs(collection(db, 'shops/shop-a/reservations')));
  await assertSucceeds(getDocs(collectionGroup(db, 'reservations')));
});

test('platform owners can read queue counters but not tenant-private invitations, memberships or queue pointers', async () => {
  const db = signed('owner');
  await assertFails(getDoc(doc(db, 'shops/shop-a/members/barber')));
  await assertFails(getDoc(doc(db, 'shops/shop-a/members/customer')));
  await assertFails(getDoc(doc(db, 'shops/shop-a/invitations/private')));
  await assertSucceeds(getDoc(doc(db, 'shops/shop-a/meta/queue')));
  await assertFails(getDoc(doc(db, 'shops/shop-a/publicQueue/r1')));
  await assertFails(getDoc(doc(db, 'activeReservations/customer')));
});

test('admin record with a non-owner role does not grant platform access', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'admins/limited'), { role: 'staff' });
  });
  const db = signed('limited');
  await assertFails(getDocs(collection(db, 'profiles')));
  await assertFails(getDocs(collectionGroup(db, 'reservations')));
});

test('ordinary users cannot read platform-wide data', async () => {
  const db = signed('outsider');
  await assertFails(getDocs(collection(db, 'profiles')));
  await assertFails(getDocs(collection(db, 'shops')));
  await assertFails(getDoc(doc(db, 'shops/shop-a')));
  await assertFails(getDocs(collectionGroup(db, 'reservations')));
});

test('unverified platform owners cannot read admin or dashboard data', async () => {
  const unverified = env.authenticatedContext('owner', {
    email: 'owner@example.com',
    email_verified: false,
  }).firestore();
  await assertFails(getDoc(doc(unverified, 'admins/owner')));
  await assertFails(getDocs(collection(unverified, 'profiles')));
  await assertFails(getDocs(collection(unverified, 'shops')));
  await assertFails(getDocs(collectionGroup(unverified, 'reservations')));
});

test('admin access remains read-only and cannot be self-granted', async () => {
  const admin = signed('owner');
  const user = signed('customer');
  await assertFails(updateDoc(doc(admin, 'shops/shop-a'), { status: 'closed' }));
  await assertFails(updateDoc(doc(admin, 'profiles/customer'), { role: 'barber' }));
  await assertFails(setDoc(doc(user, 'admins/customer'), { role: 'owner' }));
});
