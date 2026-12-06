# BARBERLY Admin Dashboard deployment

The dashboard uses the existing Firebase project `barberly-1f089` and is built from this directory with `npm run build`. Firebase Hosting serves `admin/dist/`.

## Firestore rules are part of the release

The supported owner edits are authorized by `firebase/firestore.rules`. Deploying the dashboard bundle without matching rules will not enable the new direct-write actions. Validate rules with Auth and Firestore emulators first, then deploy `firestore:rules` only after explicit approval. Deploy Hosting separately after the dashboard build succeeds.

The dashboard does not require Cloud Functions for profile edits, in-platform suspension, shop metadata/status changes, subscription changes, or owner-authored audit entries. Cloud Functions deployment is not part of this free-plan path and must not be attempted as part of this dashboard release.

Never place service-account JSON, private keys, passwords, or other secrets in dashboard source or client bundles. Do not weaken rules or expose general client write permissions to make UI controls appear functional.
