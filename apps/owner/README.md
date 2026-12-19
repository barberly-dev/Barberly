# BARBERLY Owner Android App

The owner application is a native Flutter application. It does not embed the
React dashboard and does not use WebView.

## Native capabilities

- Firebase Authentication sign-in with the existing owner account.
- Requires a verified email and the existing `admins/{UID}` document with
  `role: owner`.
- Reads owner-visible profiles, shops, reservations, and audit logs directly
  from the existing Firestore project `barberly-1f089`.
- Includes native overview, shop/account management, queue status actions,
  subscription editing, reports, ratings, app update status, audit history,
  and system status screens.
- Shop and account removal are reversible BARBERLY soft-delete operations.
  Firebase Authentication identities and business history are retained.
- Shop archive is blocked while its queue has active reservations.
- Arabic-first RTL Material 3 interface with persistent light/dark themes, accessible
  contrast, larger administrative action targets, refresh, and native Android back
  navigation.
- Release version: `2.3.0+14`; the owner package remains separate from barber and customer.

## Firebase safety

The app uses the existing Firebase project and the existing owner authorization
model. It does not create a Firebase project, alter Auth providers, deploy
Cloud Functions, or change Firestore security rules.

The web dashboard remains separately available at:
https://barberly-1f089.web.app/

## Build

Run `flutter pub get`, `dart format lib test`, `flutter analyze`, and
`flutter test` from this directory. The repository Flutter CI builds a
universal release APK containing armeabi-v7a and arm64-v8a.
