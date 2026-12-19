# BARBERLY

Arabic-first queue and appointment management for independent barbers.

## Applications

- **Barber Android app:** one barber owns one shop account, manages its queue, adds walk-in customers, issues private customer invitations, and controls shop availability.
- **Customer Android app:** joins one shop through the barber's private, expiring QR invitation, books a queue turn, follows live status, and cancels an eligible reservation. It also includes an offline haircut inspiration gallery with eight original vector illustrations, locally saved favorites, an on-device style quiz, activity badges, and hair-care tips.
- **Owner web dashboard:** manages platform accounts, shops, reservations, and barber subscription status.

## Approved product rules

- Each barber operates and purchases their own BARBERLY subscription separately. There is no multi-barber/staff management inside one shop account.
- Customers use BARBERLY for free. Trials are disabled by default and are never granted automatically; the owner may manually grant a trial or activate a barber subscription. Payment proof is not required in the current manual activation process.
- Sign-in accepts an Algerian phone number or email address plus a password. Email verification and SMS verification are not required. Phone-number ownership is not proven by password login; the barber checks the customer in person before accepting the private invitation.
- Shop discovery is private/manual only. There is no public directory, city search, map, or open discovery.
- Suspending an account blocks BARBERLY features; it does not disable the user's Firebase Authentication identity.
- Ratings are intended to be available only to customers linked to the same shop. Repeat-customer visit history is intended for the barber/shop owner, not a platform-wide marketing analytics system.

## Repository layout

- `apps/barber` — barber Flutter app.
- `apps/customer` — customer Flutter app.
- `packages/barberly_core` — shared app UI, Firebase integration, and queue operations.
- `firebase/firestore.rules` — production Firestore security rules.
- `firebase/firestore.indexes.json` — required Firestore indexes.
- `admin` — owner-only React dashboard.
- `functions` — retained legacy backend and emulator/security tests; Cloud Functions are not part of the current Spark-first production path.

## Firebase project

The existing Firebase project is `barberly-1f089` in `europe-west1` on the Spark plan. Do not create a replacement project, enable billing, or deploy Cloud Functions as part of ordinary BARBERLY development.

## Current published Android version

BARBERLY **3.1.0 (build 14)** is published for the Barber and Customer apps. The release also includes the native Owner Android app (version 2.3.0). Each application is distributed as one signed APK for ARMv7 and ARM64. The release workflow verified package identity, SHA-256, signing certificates, and upgrade compatibility for the Barber and Customer apps. Customer gallery artwork is drawn locally in Flutter; no haircut photos are downloaded from the network.

- [BARBERLY 3.1.0 release](https://github.com/barberly-dev/BARBERLY-Updates/releases/tag/V3.1.0)
- [Owner dashboard](https://barberly-1f089.web.app/)

## Notifications

The current queue notifications use local notifications driven by Firestore listeners while the relevant app process is active. They are not guaranteed after the app is terminated. Reliable immediate push delivery needs a trusted server-side sender; no such Cloud Functions deployment is enabled.

## Development and release safety

Pull requests and CI validate source code and tests. Android release builds and publication run only after explicit release authorization and verify APK identities, signing certificates, and checksums. Firebase production data, rules, and Hosting are managed separately and must not be changed by an ordinary Android release.
