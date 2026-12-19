# BARBERLY Admin Dashboard

Arabic RTL owner console connected to the existing Firebase project `barberly-1f089`.

## BARBERLY owner-console maintenance scope

- Owner-only management of platform accounts, barber shops, reservations, and subscription/trial status.
- New barber shops start with a server-timed 14-day trial.
- Active barber plans are monthly or yearly; customer accounts remain free.
- Owner controls support safe profile/status updates, in-platform account suspension/reactivation, reversible account/shop archiving, shop operation settings, subscription dates/plans, and validated reservation transitions.
- Owner actions are recorded in an append-only audit log.
- The owner console remains restricted to the verified, manually provisioned platform owner.
- Customer/barber registration and login support email or Algerian phone plus password without email/SMS verification. This does not verify phone ownership; the barber must check the customer in person before accepting the private shop link.
- The existing private invitation QR flow remains; there is no public shop directory.

## Firebase connection

The registered Firebase Web app is **BARBERLY Admin Dashboard**. Its public web configuration is prefilled as safe defaults in `src/firebase.js`. These Firebase web config values are not service-account credentials. Never put service-account JSON, private keys, or signing credentials in this directory.

## Setup

1. In Firebase Authentication, enable Email/Password.
2. Create the owner account and verify its email.
3. In Firestore Console create `admins/{UID}` with `{ "role": "owner" }`.
4. From this directory run `npm install`, then `npm run dev`. Use `npm run build` for production output.

## Security boundary

Firestore rules continue to deny browser-side administrative writes. The dashboard performs its supported owner actions directly through Firestore transactions under narrowly scoped owner checks in `firebase/firestore.rules`. The rules require a verified email and an `admins/{uid}` document with `role: "owner"`, validate changed fields, protect queue counters and active-reservation references during terminal transitions, and restrict `adminAuditLogs` to append-only owner writes.

Suspension blocks BARBERLY features but does not disable Firebase Authentication. Hard deletion and changing owner privileges remain intentionally excluded. Reversible archive/restore is supported for accounts and shops; it preserves historical reservations, reviews, and audit records. Archiving a shop blocks new reservations through Firestore rules without deleting its data. Billing collection and customer subscriptions remain excluded. Cloud Functions are not required for the Spark-compatible owner dashboard path and remain outside this release deployment.

## Data limits

Each manual sync loads at most 1,000 profiles, 500 shops, and 500 reservation documents across shop subcollections. Reports and exports describe only the loaded records. They are not lifetime totals when a collection exceeds its limit. The reservation view depends on the existing collection-group `createdAt` index.

## Hosting

The live dashboard is hosted at `https://barberly-1f089.web.app`. Changes are built and validated by **BARBERLY Admin Dashboard CI**. Live Hosting and the required Firestore index are deployed only through the protected workflow after successful CI and an explicit deployment marker or manual confirmation.

## CI and release controls

Pull requests validate the dashboard bundle without deploying it. The main-branch release workflow produces single universal APKs for the Barber and Customer apps. It verifies the V2.0.0 baseline APK checksums, package identities, and signing certificate before creating a later release. Ordinary feature branches and pull requests cannot publish Android releases.

## Owner data state and migration

The last owner-dashboard state confirmed by the platform owner contained no tenant shops, accounts, or reservations (owner account only). New shops therefore receive their 14-day trial at creation. Do not restore prior test shops without assigning a valid monthly/yearly plan or a new trial.

## Maintenance

The dashboard uses each audit record's `createdAt` field, filters accounts by platform status as well as role, and orders profile/shop lists by their creation timestamp. Accounts without an explicit suspension status are displayed as active; this display default does not modify stored records.
