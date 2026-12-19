# BARBERLY Android updates

## Official public update channel

The in-app updater reads the public manifests from [barberly-dev/BARBERLY-Updates](https://github.com/barberly-dev/BARBERLY-Updates):

- Barber: `https://raw.githubusercontent.com/barberly-dev/BARBERLY-Updates/main/barber.json`
- Customer: `https://raw.githubusercontent.com/barberly-dev/BARBERLY-Updates/main/customer.json`

The manifests currently advertise BARBERLY **2.0.1 (build 10)**:

- Barber package: `com.barberly.barberly_barber`
- Customer package: `com.barberly.barberly_customer`

## Client verification

Before offering installation, the app:
1. Fetches the manifest over HTTPS with a cache-busting query.
2. Validates the JSON fields and expected Android application ID.
3. Compares the version and build number with the installed app.
4. Downloads the APK over HTTPS.
5. Verifies the downloaded file against the manifest SHA-256.
6. Opens Android's package installer for the user's explicit confirmation.

Malformed manifests, package-ID mismatches, non-HTTPS URLs, oversized downloads, and checksum mismatches must stop the update.

## Published release

The signed 2.0.1 APKs were published in [release V2.0.1](https://github.com/barberly-dev/BARBERLY-Updates/releases/tag/V2.0.1). CI verified both APK package identities, signing certificates, SHA-256 digests, and compatibility with the 2.0.0 baseline.

## Release safety

The Android build/release workflow in `barberly-dev/BARBERLY` is currently paused by an explicit job-level guard. The existing 2.0.1 release and manifests remain published and enabled. Do not remove the guard, change the public manifests, or publish another tag/APK without separate production authorization.

For the next release, update both app version/build numbers together, build one universal APK per app, verify the established signing certificate and package IDs, compare checksums, publish the exact binaries, and only then update both manifests.
