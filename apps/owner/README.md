# BARBERLY Owner Android App

A small Android shell for the existing owner-only dashboard. The dashboard UI,
Firebase authentication, authorization checks, and Firestore operations remain
served by the existing Firebase Hosting site. The APK does not embed Firebase
credentials or create a second Firebase application.

- Live dashboard: https://barberly-1f089.web.app/
- Only the existing owner login can access administrative functions.
- HTTPS navigation is restricted to the BARBERLY dashboard; external HTTPS,
  telephone, and email links open in the system app.
- Requires an internet connection.
- The web dashboard remains available independently in a browser.

This wrapper is intentionally lightweight. It is not a second implementation
of the administrative business logic.
