# BARBERLY Admin Dashboard

Arabic RTL owner console connected to the existing Firebase project `barberly-1f089`.

## Current dashboard scope

- Verified Firebase Email/Password owner sign-in; the owner must have `admins/{uid}` with `role: "owner"`.
- Platform overview for profiles, shops, and recent reservation activity, with explicit read limits.
- Search, status/role filtering, record detail inspection, and CSV exports.
- Account profile edits and in-platform suspension/reactivation.
- Shop profile edits, open/close/suspend controls, and subscription/trial plan and date management.
- Owner-authored, append-only audit entries in `adminAuditLogs`.
- Reservation inspection. Direct owner transitions remain unavailable because they must update several queue documents atomically.
- Release links and system status.

## Free-plan security model

Administrative edits use Firestore write batches from the dashboard. Firestore rules require a verified owner identity and a provisioned owner document, validate the allowed fields, block owner self-suspension, and deny audit-record updates/deletes.

A suspended account can still read its own `profiles/{uid}` document so both Android apps can show the suspension notice. It loses access to shop membership, invitations, queue and reservation operations. Suspension changes `platformStatus` inside BARBERLY only; it does not disable Firebase Authentication.

Audit entries are client-originated owner records. They are append-only from the client, but are not cryptographically server-attested and must not be described as tamper-proof server logs.

## Deliberate limitations

- Hard deletion, changing owner privileges, and disabling Firebase Authentication are not available.
- Direct reservation status transitions are not available from the free dashboard. Use the Barber app so reservation state, queue counters, public queue, and active-reservation references remain consistent.
- New shop creation continues through the Barber app's existing atomic setup flow.
- APK publishing and Firebase Authentication user administration are not part of the dashboard.
- Cloud Functions are not required for the supported dashboard write actions.

## Firebase connection and local build

The registered Firebase Web app is BARBERLY Admin Dashboard. Public web configuration defaults are in `src/firebase.js`; these are not service-account credentials. Never place service-account JSON, private keys, or signing credentials in this directory.

1. Enable Email/Password in Firebase Authentication.
2. Create and verify the owner account.
3. In Firestore Console create `admins/{UID}` with `{ "role": "owner" }`.
4. Run `npm install` and `npm run dev` from this directory. Use `npm run build` for production output.

Each dashboard sync loads at most 1,000 profiles, 500 shops, and 500 reservation documents. Reports and exports describe only those loaded records. The reservation view depends on the existing collection-group `createdAt` index.

## Production deployment

The live dashboard is `https://barberly-1f089.web.app`. This branch is code-only: validate Firestore rules and dashboard build in CI before any production release. Deploy the matching Firestore rules and Hosting bundle only after separate explicit approval.
