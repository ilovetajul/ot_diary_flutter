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


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

Artifacts: [Debug APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201) · [Unsigned release-mode APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362) · [pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708) · [Coverage](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094).

Safe Build Run #227 failed only at the explicit Production release gate: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were built/uploaded. No production-signed APK was created. This evidence is for source commit 84a593fe; later report-only commits have fresh CI pending.


## 2.2.4 Emulator verification — 2026-12-02

CI Run #46934329035 completed the Firebase Rules job successfully: **13 PASS, 0 FAIL**. Coverage includes unauthenticated access denial, own/foreign UID database access, profile limits, OT hour/date/leap-day checks, monthly target limits, holiday add/tombstone/calendar checks, owner profile-photo upload, foreign UID upload denial, filename/MIME validation, 5 MiB size boundary, and unauthenticated upload denial.

**Important boundary:** this validates the committed Rules files in Firebase Emulators only. It does not prove that the same Rules are deployed to the live Firebase project. Live Rules remain NOT DEPLOYED / NOT VERIFIED; no production data was written or changed.


## 2.2.4 — Latest Emulator verification (2026-12-02)

Production Readiness CI Run #46934705475 completed **13 PASS, 0 FAIL** for the committed Realtime Database and Storage Rules.

The passing checks cover unauthenticated access denial, own/foreign UID database access, profile limits, OT hour/date/leap-day validation, monthly target limits, holiday add/tombstone/calendar validation, owner profile-photo upload, foreign UID upload denial, filename/MIME validation, the 5 MiB size boundary, and unauthenticated upload denial.

**Important boundary:** these are Firebase Emulator tests against the committed Rules files. They do not prove that the same rules are deployed to the live Firebase project. Live Rules remain NOT DEPLOYED / NOT VERIFIED; no production data was written or changed.
