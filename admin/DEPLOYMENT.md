# BARBERLY Admin Dashboard

The production dashboard is hosted by Firebase Hosting in the existing `barberly-1f089` project.

The application is built from this directory with `npm run build` and verified before every deployment; Firebase Hosting serves the generated `dist/` directory. Deployment uses the protected `FIREBASE_SERVICE_ACCOUNT_BARBERLY_1F089` GitHub Actions secret and the existing Hosting configuration in the repository root.

Do not place service-account JSON, API keys, passwords, or other secrets in this directory. Live deployments must be performed only through the protected deployment workflow.


## Owner management deployment

The owner console calls the `admin*` callable functions in `europe-west1`. The functions require a verified Firebase identity and a matching `admins/{uid}` owner record. Browser Firestore writes remain restricted by the existing rules.

The protected deployment workflow can deploy Hosting only after the dashboard CI bundle succeeds. Cloud Functions can deploy only after the Firebase emulator validation succeeds. A one-time deployment requires the matching explicit marker in the approved commit message; manual dispatch remains available with its confirmation input set to true. Functions deployment is restricted to Cloud Functions, and Hosting deployment applies the existing reservation index configuration before deploying the dashboard.

Do not add service-account credentials to the repository, dashboard environment, or client bundle.
