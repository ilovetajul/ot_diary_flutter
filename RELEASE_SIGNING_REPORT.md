# Release Signing & Update Compatibility — 2.2.2

- App ID: `com.otdiary.app`
- Version: `2.2.2+5`; Android versionCode 5.
- Debug APK and Release-mode APK were built and uploaded by Main Run #134 and Stability Run #75.
- Release-mode APK uses debug signing and is labeled debug-signed.

**BLOCKED:** No production keystore or matching old production certificate was available to compare. No `apksigner verify` certificate match was established. Do not claim update compatibility or production readiness.

Do not uninstall the currently installed app. Back up local OT/Profile data before attempting any update; signature mismatch can prevent an in-place install.

## 2.2.3 signing update

- App ID: `com.otdiary.app`
- Version: `2.2.3+6`; Android versionCode 6.
- Gradle release config uses private environment signing only and has no debug-signing fallback.
- Run #116 produced an **unsigned release-mode test APK** (artifact ID `15371721346`); it is not production signed and is not update-compatible with an existing signed app.
- Production keystore and expected certificate SHA-256 were not supplied/verified in this execution. Production signing remains **BLOCKED**.
- Do not uninstall the current app. Do not attempt update installation until matching certificate is confirmed and the signed APK passes `apksigner verify --verbose --print-certs`.


## 2.2.3.1

VersionName 2.2.3.1, versionCode 7; pubspec SemVer 2.2.3+7; applicationId com.otdiary.app. Production signing BLOCKED: no private keystore or matching certificate supplied. Safe Build's production gate must fail when signing unavailable. Do not uninstall current app or install unsigned APK as update.


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

- [Debug APK artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201)
- [Unsigned release-mode test APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362)
- [Resolved pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708)
- [Coverage report](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094)

Safe Build Run #227 failed only at `Production release gate`: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were uploaded; no production-signed APK was created. This evidence is for source commit 84a593fe; later report-only commits have fresh CI pending.


## 2.2.4 — Current release gates (2026-12-02)

- Source head before CI-only KVM workflow adjustment: `8edd47c864c92ba462762b2bdc75561e1c128d1b`.
- Production Readiness CI #46922135567: **FAIL** because the Android emulator's Android Package Manager / Activity Manager services were unavailable when ADB tried to install the integration-test APK. The test process failed before any Backup/Restore assertion ran.
- In that same run, Flutter Analyze passed, 73 Flutter tests passed, coverage gates passed (30.20% overall; all enforced critical-file thresholds passed), Firebase Rules Emulator passed 13/13, and Debug plus unsigned release-mode APK artifacts were uploaded.
- Safe APK Build #46922135539: **SUCCESS**. The release-mode APK is explicitly unsigned; production certificate verification was skipped because no private keystore/certificate secrets were configured.
- Workflow adjustment commit: `e88d2c144e8d0b736eb1989a9687fa2049a0f0f1`. The Android integration job now enables/checks KVM, refuses unstable TCG fallback, and checks Package Manager and Activity Manager readiness before Firebase tests.
- The KVM-adjusted workflow has **not yet received a fresh CI result**. Do not treat the prior failed emulator run as verification of this change.
- PR #5 remains Draft and unmerged. Live Firebase Rules deployment/state has not been changed or verified.
- Physical-device tests and production signing remain outstanding. No production-signed APK is approved.

See `RELEASE_SIGNING_SETUP.md` for the required secure signing setup and `PHYSICAL_DEVICE_TEST_PLAN.md` for the manual device test checklist.


## Additional restore hardening — awaiting CI (2026-12-02)

- Corrected a misplaced profile-queue guard so a pending whole-profile save no longer blocks an unrelated OT restore.
- Added validation before a queued profile value can be written back into the local profile cache.
- Added safe cache reconciliation for offline set-if-absent monthly-target and holiday restores: an existing cloud target can replace the queued cache value only if the cache has not since changed; a cloud holiday deletion tombstone removes the stale restored holiday only while the local cache still contains that queued restore.
- Added pure unit tests for target precedence and holiday tombstone behavior, plus Android/Firebase integration tests for pending profile + OT restore and offline target/holiday cloud-wins reconciliation.
- These additions are committed on PR #5 but have **not yet been run by CI**. The last verified CI result remains the 2026-12-02 run documented above.
