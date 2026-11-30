# Bug Fix Report — OT Diary 2.2.1

## Implemented and CI-validated

- Removed Android/iOS folder deletion and `flutter create` from the main build workflow.
- Removed ZIP auto-apply/auto-push behavior from feature CI.
- Reduced CI repository permissions and disabled checkout credential persistence.
- Synchronized app version to 2.2.1+4 / Android versionCode 4.
- Changed malformed pending queue handling to preserve raw data and fail explicitly.
- Added account UID capture and path checks for pending sync and photo upload.
- Added database-layer date/hour validation for OT saves and imports.
- Added date-aware finite/range filtering to cached/cloud OT decoding.
- Added centralized OT validator and boundary tests.
- Added Settings controls for immediate and approximately two-minute test notifications.

## Analyzer defect corrected

An intermediate commit duplicated `getProfile()`. Run #32 detected the analyzer error. The duplicate was removed. Run #37 subsequently passed Analyze, unit/widget tests and both APK build/upload paths on commit `993d4ff...`.

## Remaining

- Verify immediate/scheduled notifications on a physical device.
- Expand offline sync, conflict, backup/restore, auth/account-switch and widget tests.
- Verify Firebase Rules in the live project.
- Configure and verify production signing.
- Complete PDF/CSV, holiday/target sync and full device tests.

## 2.2.2 final stability changes (CI verified)

Source commit: `0301f31abc05b0c92f755034e9c6bf62d5028671`

- Added strict finite/non-negative registration numeric validation and duplicate-submit guard.
- Added UID-bound, password-free profile recovery draft after Firebase account creation.
- Validated profile-photo binary signature (JPEG/PNG/WebP) and size (<5 MiB).
- Tightened backup completeness and preserved pending operations in export.
- Added bounded exponential sync retry and distinct sync status; Permission Denied does not loop automatically.
- Added UID-scoped cloud queue support for monthly targets and holidays; existing local values migrate additively.
- Updated Main Build Workflow and version 2.2.2+5.

CI: Stability Run #75 PASS; Main Build Run #134 PASS.

Open: restore conflict/partial-failure reporting, live Firebase Rules verification, device testing, production signing and performance/multi-device tests.

## 2.2.3 changes — source and CI evidence

Source commit: `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`

- Captured persisted OT value before optimistic edits; failed save/invalid input restores it.
- Locked OT inputs during save/reset and committed dirty entries before month change.
- Isolated sync retry timer by UID.
- Removed non-cancelling timeouts around RTDB mutations to prevent late stale writes.
- Corrected Storage Rules pattern syntax and added leap-day validation.
- Added Firebase Rules Emulator regression cases.
- Version 2.2.3+6 and release signing without debug fallback.

Run #116 PASS: Analyze, 18 Flutter tests, coverage generation, Debug and unsigned release-mode APK. Emulator: 12 PASS/0 FAIL.

Open: production signing, live Rules deployment, committed `pubspec.lock`, restore preview/full profile restore, true cloud/local snapshot consistency, and integration/device tests.


## 2.2.3.1 correction

Fixed holiday regex/calendar validation and duplicate dates; additive target/holiday sync; offline OT restore queue; missing-only profile restore; non-cancelling RTDB/photo mutation timeout race; Firebase holiday date rules. Added selectable restore preview and result summary. Run #168: Analyze, Flutter tests, coverage and Rules PASS; APK build IN PROGRESS. Signing/live Rules/device tests remain blocked/not tested.


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Production Readiness CI Run #168 COMPLETED SUCCESS:
- Analyze PASS
- Flutter unit/widget tests: 20 PASS
- Coverage generation PASS
- Firebase Rules Emulator: 12 PASS, 0 FAIL
- Android embedding verification PASS
- Debug APK build and upload PASS
- Release-mode unsigned test APK build and upload PASS

Artifacts:
- Debug APK: https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201
- Unsigned release-mode test APK: https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362
- Resolved pubspec.lock artifact: https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708
- Coverage report: https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094

Safe Build Run #227 COMPLETED FAILURE ONLY at `Production release gate`:
`PRODUCTION SIGNING = BLOCKED. Missing private keystore or matching certificate verification.`
Debug and unsigned release-mode artifacts were built/uploaded before this intentional gate. This is not a production-signed APK.

The above evidence is for source commit 84a593fe; report-only commits follow it. Latest documentation head has a fresh CI run pending/in progress.
