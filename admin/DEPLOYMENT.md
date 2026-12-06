# BARBERLY Admin Dashboard

The production dashboard is hosted by Firebase Hosting in the existing `barberly-1f089` project.

The application is built from this directory with `npm run build` and verified before every deployment; Firebase Hosting serves the generated `dist/` directory. Deployment uses the protected `FIREBASE_SERVICE_ACCOUNT_BARBERLY_1F089` GitHub Actions secret and the existing Hosting configuration in the repository root.

Do not place service-account JSON, API keys, passwords, or other secrets in this directory. Live deployments must be performed only through the protected deployment workflow.


## Owner management deployment

The owner console performs its supported management actions through Firestore transactions. The rules require a verified Firebase identity and a matching `admins/{uid}` owner record, validate every modified field, preserve queue invariants, and write immutable audit records. The dashboard does not require Cloud Functions for these actions.

The protected deployment workflow can deploy Hosting only after the dashboard CI bundle succeeds. Cloud Functions are not required for this Spark-compatible management path. Firestore rules still must be validated in the emulator and then deployed as a separate, explicitly approved production step. Hosting deployment is a separate workflow and is not triggered by this change.

Do not add service-account credentials to the repository, dashboard environment, or client bundle.
