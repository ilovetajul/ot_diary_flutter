# Firebase Rules Verification — 2.2.2

- Realtime Database Rules template and Storage Rules template were reviewed as source files.
- Expected UID scope: user access restricted to `users/{uid}`; profile photo path `users/{uid}/profile/`.
- Monthly target and holiday settings are additive under `users/{uid}/settings/`.
- Profile photo validator requires JPEG/PNG/WebP signature and size <5 MiB.

**NOT DEPLOYED / NOT VERIFIED:** No Firebase Emulator Rules test run was performed and no Live Rules deployment was made. No production Firebase test data was written. Rules templates alone do not prove live security.

Required before release: run unauthenticated/own UID/other UID read-write tests, invalid/oversized photo tests in Emulator, inspect live rules and confirm deployment.
