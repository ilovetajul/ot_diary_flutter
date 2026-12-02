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

Source head: `577426d898b8ff0fb00c461fc427aac120f5fc1e`.

Production Readiness CI Run #46934705475: **SUCCESS**.
- Flutter Analyze: PASS.
- Flutter unit/widget tests: 79 PASS.
- Coverage: 29.75% overall; enforced gates PASS.
- Android/Firebase Emulator Integration: 9/9 PASS.
- Firebase Rules Emulator: 13/13 PASS.
- Debug APK: built and uploaded.
- Release-mode APK: built and uploaded, **unsigned test artifact only**.

Artifacts:
- [Debug APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46934705475/artifacts/15637310904)
- [Unsigned release-mode test APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46934705475/artifacts/15637440893)
- [Coverage report](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46934705475/artifacts/15636837587)
- [Resolved pubspec.lock](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46934705475/artifacts/15636844696)

Safe APK Build #46931082626 reported production signing **BLOCKED**: the required private keystore/password/alias/certificate secrets were unavailable, so certificate verification was skipped. No production-signed APK has been created. Do not install the debug or unsigned APK as an update over the existing production app.

Additional restore hardening is now exercised by the passing 9/9 emulator integration suite: pending whole-profile update isolation, queued profile value validation, offline monthly-target reconciliation, and holiday deletion-tombstone reconciliation.

**Remaining release blockers**
- Physical-device install, sync, backup/restore, reboot and account-isolation validation.
- Original production keystore and matching certificate fingerprint must be configured as GitHub Actions secrets by the repository owner. Do not send the keystore or passwords in chat or commit them.
- Live Firebase Rules deployment/state must be checked in the Firebase project; emulator tests do not prove production deployment.
- Final PR review and merge only after the above gates are cleared.

PR #5 remains Draft and unmerged. Production release status: **NO-GO** until the original signing identity is verified and all remaining release gates pass.

See `RELEASE_SIGNING_SETUP.md` for secure signing setup and `PHYSICAL_DEVICE_TEST_PLAN.md` for the manual device checklist.
