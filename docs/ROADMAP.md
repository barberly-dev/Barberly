# BARBERLY Development Roadmap

Last reviewed: 2026-12-19

## Delivered: BARBERLY 2.0.1 (build 10)

- Separate barber and customer Android apps.
- Private, expiring, single-use shop invitation QR.
- Phone-or-email plus password sign-in without email/SMS verification.
- Barber-side in-person customer verification.
- Server-timed 14-day barber trial and monthly/yearly subscription enforcement.
- Owner-only web dashboard with shop/account/reservation/subscription actions and append-only audit log.
- Firestore rules-only production deployment and signed universal APK release V2.0.1.
- Existing Firebase project and Spark plan preserved.

## Phase 2 — Customer trust and returning-customer service

### 2.1 Ratings

- Let a customer rate only their own completed reservation.
- One rating per completed reservation.
- Show average rating and rating count to customers connected to the same shop and to that shop's barber.
- Never expose ratings in a public shop directory.
- Keep ratings simple (1–5 stars); no public profile, no broad analytics.

### 2.2 Repeat-customer history

- Let the barber open a customer card from the queue and see prior visits, completed-visit count, and last visit.
- Match registered customers by UID and walk-in customers by normalized phone when provided.
- Keep this information inside the relevant shop only.
- Do not add platform-wide customer tracking or marketing analytics.

### 2.3 Verification and safety

- Firestore rules must enforce ownership, completed status, one rating per reservation, and same-shop read access.
- Add emulator tests for allowed and denied rating writes and private visit-history reads.
- Add indexes for customer visit-history queries.
- Preserve old reservation documents; no destructive migration.

## Phase 3 — Notifications without paid Firebase services

- Current local notification listeners work while the app process is active.
- Evaluate Android WorkManager periodic polling as a best-effort fallback. Android periodic work has a 15-minute minimum and may be delayed by Doze, battery optimization, OEM restrictions, or force-stop.
- Do not promise instant or guaranteed notifications after app termination without a trusted server sender.
- Do not deploy Cloud Functions or enable billing in this phase.

## Phase 4 — Dashboard quality and operations

- Preserve the current owner-only console and audit trail.
- Improve large-dataset navigation with safe pagination and explicit loaded-record boundaries.
- Make subscription and trial edge cases easier to inspect.
- Add only operational tools needed by the platform owner; avoid revenue/marketing/peak-hour analytics.
- Keep internal suspension separate from Firebase Authentication disablement.
- Keep permanent deletion outside ordinary operations to protect queue and audit history.

## Deferred

- Payment collection until a suitable local provider and legal requirements are selected.
- Reliable immediate push notifications until an authorized trusted sender is available.
- Multi-barber/staff management inside a single shop.
- Customer subscriptions.
- Public shop discovery, city search, maps, or public listings.

## Production controls

The 2.0.1 release and manifests remain published. As of 2026-12-12, Android release publication and automatic production Hosting deployment were deliberately paused with workflow guards. Continue branch/PR CI and emulator tests, but do not remove those guards, deploy Hosting/indexes/rules, or publish new APKs/tags without separate production authorization.
