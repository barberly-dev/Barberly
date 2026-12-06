# BARBERLY Admin Dashboard

Arabic RTL owner console connected to the existing Firebase project `barberly-1f089`.

## Current dashboard scope

- Verified Firebase Email/Password owner sign-in and password-reset / email-verification flows.
- Owner authorization requires a manually provisioned `admins/{uid}` document with `role: "owner"`.
- Platform overview for profiles, shops, and recent reservation activity.
- Search, status/role filtering, record detail inspection, and CSV exports for accounts, shops, reservations, and reports.
- Operational reports for account roles, shop states, reservation states, cancellation/no-show rates, and shop cities.
- Subscription/trial management (plan, status, trial end and subscription end) through validated owner-only Firestore transactions.
- Owner actions for shop profile/status, account profile and suspension/reactivation, and reservation status transitions.
- An append-only administrative audit log with the latest 100 recorded changes.
- Release-channel links for Barber and Customer apps.
- System status and explicit data-read limits.

## Firebase connection

The registered Firebase Web app is **BARBERLY Admin Dashboard**. Its public web configuration is prefilled as safe defaults in `src/firebase.js`. These Firebase web config values are not service-account credentials. Never put service-account JSON, private keys, or signing credentials in this directory.

## Setup

1. In Firebase Authentication, enable Email/Password.
2. Create the owner account and verify its email.
3. In Firestore Console create `admins/{UID}` with `{ "role": "owner" }`.
4. From this directory run `npm install`, then `npm run dev`. Use `npm run build` for production output.

## Security boundary

Firestore rules continue to deny browser-side administrative writes. The dashboard performs its supported owner actions directly through Firestore transactions under the narrowly scoped owner checks in `firebase/firestore.rules`. The rules require a verified email and an `admins/{uid}` document with `role: "owner"`, validate each changed field, protect queue counters and active-reservation references during terminal transitions, and restrict `adminAuditLogs` to append-only owner writes. Cloud Functions are not used by this Spark-compatible dashboard path.

Supported owner actions include account profile edits and in-platform suspension/reactivation, shop profile and open/close controls, service-duration changes, subscription plan/status/date management, safe reservation transitions with queue-counter reconciliation, CSV exports, reports, and the latest 100 immutable audit records. Suspension blocks BARBERLY features but does not disable Firebase Authentication. Hard deletion, changing owner privileges, billing collection, and publishing APK releases remain intentionally excluded.

Never place service-account credentials in browser code or weaken tenant rules to make UI buttons appear functional. Cloud Functions and Hosting are deployed only through the protected workflows after successful validation and an explicit deployment marker or manual confirmation.

## Data limits

Each manual sync loads at most 1,000 profiles, 500 shops, and 500 reservation documents across shop subcollections. Reports and exports describe only the loaded records. They are not lifetime totals when a collection exceeds its limit. The reservation view depends on the existing collection-group `createdAt` index.

## Hosting

The live dashboard is hosted at `https://barberly-1f089.web.app`. Changes are built and validated by **BARBERLY Admin Dashboard CI**. Live Hosting deployment is a separate protected workflow and must not be triggered as part of a preview or pull-request validation.


## CI cost controls

Pull requests and normal pushes validate Dart formatting, static analysis, and Flutter tests without building APK artifacts. APK packaging and signature checks are reserved for a deliberate manual run of the Flutter CI workflow after the Firebase Android repository variables and release-signing secrets are available. This avoids repeated full Android builds during dashboard and rules reviews.


## Dashboard maintenance (December 2026)

The owner console displays audit timestamps from each audit record's `createdAt` field, filters accounts using their platform status as well as account role, and orders profile/shop lists by their creation timestamp. Accounts without an explicit suspension status are presented as active; this is a display default and does not modify stored records.
