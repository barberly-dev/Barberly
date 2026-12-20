# BARBERLY Android updates

## Official public update channel

The in-app updater reads the public manifests from [barberly-dev/BARBERLY-Updates](https://github.com/barberly-dev/BARBERLY-Updates):

- Barber: `https://raw.githubusercontent.com/barberly-dev/BARBERLY-Updates/main/barber.json`
- Customer: `https://raw.githubusercontent.com/barberly-dev/BARBERLY-Updates/main/customer.json`
- Owner: `https://raw.githubusercontent.com/barberly-dev/BARBERLY-Updates/main/owner.json`

The update channel contains one independently versioned manifest for each Android app. Barber and customer share a version; the native owner app has its own version.

- Barber package: `com.barberly.barberly_barber`
- Customer package: `com.barberly.barberly_customer`
- Owner package: `com.barberly.barberly_owner`

## Client verification

Before offering installation, the app:
1. Fetches the manifest over HTTPS with a cache-busting query.
2. Validates the JSON fields and expected Android application ID.
3. Compares the version and build number with the installed app.
4. Downloads the APK over HTTPS.
5. Verifies the downloaded file against the manifest SHA-256.
6. Opens Android's package installer for the user's explicit confirmation.

Malformed manifests, package-ID mismatches, non-HTTPS URLs, oversized downloads, and checksum mismatches must stop the update.

## Current release baseline

The current published baseline is [BARBERLY V3.3.0](https://github.com/barberly-dev/BARBERLY-Updates/releases/tag/V3.3.0):
- Barber: 3.3.0, build 16.
- Customer: 3.3.0, build 16.
- Owner: 2.5.0, build 16.

CI verifies package IDs, signatures, SHA-256 checksums and the established Barber/Customer signing compatibility before publication.

## Selective release process

The Android release workflow detects changed application paths:
- Changes inside `apps/barber/**` rebuild only Barber.
- Changes inside `apps/customer/**` rebuild only Customer.
- Changes inside `apps/owner/**` rebuild only Owner.
- Shared `barberly_core` code changes rebuild Barber and Customer. Changes to the shared update client or package dependencies rebuild all apps.
- Unchanged signed APKs are reused from the latest verified release and included in the new release bundle. Their manifests remain unchanged, so users of those apps do not receive a false update prompt.
- Only manifests for rebuilt applications are advanced.

Every APK in the release bundle is still checked for the correct package identity and common signing certificate. Each changed manifest includes the exact release download URL and SHA-256 digest for its APK. A new app build must increment its own version/build number in that app's `pubspec.yaml`.

Changing `remote-content.json` does not trigger the APK workflow; Barber and Customer fetch the content over HTTPS and keep a local cached copy. See [REMOTE_CONTENT.md](REMOTE_CONTENT.md).

Changing the Android launcher icon still requires rebuilding only the affected application because the icon is packaged inside its APK.


## Owner app updates

The native owner app uses the same verified in-app update card and the independent
`owner.json` manifest. The release workflow publishes that manifest only after
all three signed APKs have passed package identity, signing-certificate, and
SHA-256 checks. Android still requires the user to confirm installation; silent
installation is not available to ordinary consumer-installed apps.

## Platform announcements and notification delivery

The owner app can publish role-targeted announcements (all users, barbers, or
customers) to the `platformAnnouncements` collection. Firestore rules restrict
publishing to the verified platform owner and reading to the intended audience.
Barber and customer apps display a local notification when a new announcement
arrives while their app process is active and connected. This client-only
announcement path does not guarantee delivery while an app is force-stopped or
offline. Reliable background push delivery requires a trusted server sender;
service-account credentials must never be embedded in an APK.

## Persistent announcement inbox

Barber and Customer have an in-app announcement inbox. Opening an announcement marks a private per-user receipt; it does not delete or alter the original platform announcement. Users can reopen announcements from the inbox. Android normally dismisses a tapped system notification, but the announcement remains in the in-app history.

Notification taps route to the relevant announcement detail while the app is running, and launch payloads are retained for handling after a cold launch. Actual background delivery while the app is force-stopped or offline is not provided by local notifications alone; it still requires a trusted FCM sender.
