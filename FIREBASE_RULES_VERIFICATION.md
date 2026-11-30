# Firebase Rules Verification — 2.2.2

- Realtime Database Rules template and Storage Rules template were reviewed as source files.
- Expected UID scope: user access restricted to `users/{uid}`; profile photo path `users/{uid}/profile/`.
- Monthly target and holiday settings are additive under `users/{uid}/settings/`.
- Profile photo validator requires JPEG/PNG/WebP signature and size <5 MiB.

**NOT DEPLOYED / NOT VERIFIED:** No Firebase Emulator Rules test run was performed and no Live Rules deployment was made. No production Firebase test data was written. Rules templates alone do not prove live security.

Required before release: run unauthenticated/own UID/other UID read-write tests, invalid/oversized photo tests in Emulator, inspect live rules and confirm deployment.

## 2.2.3 Emulator verification

Source commit `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`; Production Readiness CI Run #116 completed **12 PASS, 0 FAIL**.

Cases passed:
- Unauthenticated Database/Storage access denied.
- Own UID profile/decimal OT allowed; foreign UID read/write denied.
- Invalid hours, impossible month/day, non-leap February 29 (2025 and 2100) denied; leap day 2024 allowed.
- Monthly target range; holiday add/delete tombstone.
- Own avatar upload allowed; foreign UID, invalid filename/MIME, >=5 MiB and unauthenticated upload denied.

**Live Rules: NOT DEPLOYED / NOT VERIFIED.** No production Firebase data was written.


## 2.2.3.1 Emulator verification

Holiday rules reject invalid calendar days, April 31, February 30/31, and non-leap Feb 29 (including 2100); 2024-02-29 is allowed. New Emulator assertions. Run #168 Rules job PASS. Live Rules NOT DEPLOYED / NOT VERIFIED.
