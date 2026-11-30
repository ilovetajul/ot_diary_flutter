## 2.2.1 — Stability (CI validated; device testing pending)

- Updated app version to 2.2.1 (versionCode 4).
- Hardened offline pending queue handling so malformed queue data is preserved for recovery instead of silently replaced with an empty queue.
- Added persistence-layer validation for OT date and hour values.
- Bound pending sync and profile-photo operations to the UID captured at operation start.
- Reworked GitHub Actions to use committed source, read-only repository permissions, and non-persistent checkout credentials.
- Added Firebase Realtime Database and Storage security-rule templates plus Bengali manual deployment instructions.
- Added immediate and approximately two-minute test notification actions in Settings.
- Run #37 passed Flutter Analyze, unit/widget tests, Android embedding checks, Debug APK build/upload and release-mode APK build/upload.
- APK artifacts were uploaded; release-mode APK is debug-signed.
- Physical-device tests, live Firebase Rules verification and production signing remain pending.

## 2.2.2+5 — Final stability patch

- Hardened registration input validation and UID-bound profile recovery.
- Added profile-photo signature/size validation.
- Improved backup completeness checks and pending-operation preservation.
- Added bounded offline sync retry and explicit sync status.
- Added additive cloud sync for monthly targets and holidays.
- Aligned Main Build Workflow with Stability CI and uploaded Debug/debug-signed Release-mode APKs.
- Verified on CI Runs #75 and #134 (both PASS).

**Release note:** Production signing, Live Firebase Rules and real-device validation remain blocked/not tested. Release-mode APK is debug-signed.

## 2.2.3+6 — Production-readiness hardening (CI validated; release gates remain open)

- Fixed OT optimistic rollback to restore the last persisted value on save failure.
- Locked OT inputs during active save/reset and committed dirty entries before month switch.
- Isolated offline retry timer by UID.
- Prevented late RTDB writes from racing newer operations by awaiting writes in worker order.
- Corrected Storage Rules pattern syntax and added leap-day validation.
- Firebase Rules Emulator: 12 PASS, 0 FAIL.
- Run #116 passed Analyze, 18 Flutter tests, coverage generation, Debug APK and unsigned release-mode APK.
- Production signing, live Firebase Rules and physical-device validation remain blocked/not tested.


## 2.2.3.1 — Final data-integrity corrections (candidate)

- Holiday calendar/leap-year validation and duplicate normalization.
- Additive target/holiday local-cloud merge; preserve tombstones.
- Offline durable OT restore and missing-only profile-field restore.
- Selectable restore preview/result summary.
- Removed non-cancelling RTDB/photo mutation timeout.
- Android versionName 2.2.3.1/code 7; Flutter SemVer 2.2.3+7.

Run #168 Analyze/tests/coverage/Rules PASS; APK build IN PROGRESS. Signing/live Rules/device verification remain open.


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

- [Debug APK artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201)
- [Unsigned release-mode test APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362)
- [Resolved pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708)
- [Coverage report](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094)

Safe Build Run #227 failed only at `Production release gate`: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were uploaded; no production-signed APK was created. This evidence is for source commit 84a593fe; later report-only commits have fresh CI pending.
