# BARBERLY Admin Dashboard

Arabic RTL owner console connected to the existing Firebase project `barberly-1f089`.

## Current dashboard scope

- Verified Firebase Email/Password owner sign-in and password-reset / email-verification flows.
- Owner authorization requires a manually provisioned `admins/{uid}` document with `role: "owner"`.
- Platform overview for profiles, shops, and recent reservation activity.
- Search, status/role filtering, record detail inspection, and CSV exports for accounts, shops, reservations, and reports.
- Operational reports for account roles, shop states, reservation states, cancellation/no-show rates, and shop cities.
- Subscription/trial visibility when subscription fields exist in shop documents; the dashboard does not invent missing plan state.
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

The current Firestore rules grant verified owners read access to the dashboard datasets. They do not grant browser-side administrative writes. This dashboard therefore does not pretend to suspend Firebase Authentication users, change shop status, alter subscription billing state, delete records, or publish releases.

Those privileged actions must be implemented through a trusted server-side administrative boundary with explicit authorization, validation, and audit logging. Cloud Functions remain frozen and are not deployed or invoked by this dashboard. Do not place service-account credentials in browser code and do not weaken tenant rules to make UI buttons appear functional.

## Data limits

Each manual sync loads at most 1,000 profiles, 500 shops, and 500 reservation documents across shop subcollections. Reports and exports describe only the loaded records. They are not lifetime totals when a collection exceeds its limit. The reservation view depends on the existing collection-group `createdAt` index.

## Hosting

The live dashboard is hosted at `https://barberly-1f089.web.app`. Changes are built and validated by **BARBERLY Admin Dashboard CI**. Live Hosting deployment is a separate protected workflow and must not be triggered as part of a preview or pull-request validation.
