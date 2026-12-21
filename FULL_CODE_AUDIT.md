# Full Code Audit — OT Diary 2.2.1

**Status:** Preliminary code audit; CI validated, not a complete final/production audit  
**Audit baseline:** `feature/ot-diary-v2.2` at `04025cb156fb15b0f1f34ecb4e94a88a420f5345`  
**Working branch:** `fix/ot-diary-v2.2.1-stability`  
**CI-validated source commit:** `993d4ff505c3bdc18fd2ca51eb28e047ebb6eda2`

## Scope inspected

- Main and feature GitHub Actions workflows
- `pubspec.yaml`, Android Gradle, Manifest and app identity
- `DatabaseService`: local cache, pending queue, OT save/reset, profile/photo, import/export
- `ExtraTools`: backup snapshot/restore, OT validation, CSV/PDF
- Notification service
- MainActivity file picker channel and Android home-screen widget
- Home and Settings screen save/input flows
- Existing tests and Firebase client configuration
- Stability CI configuration and generated APK artifacts

## Findings and disposition

| Finding | Severity | Status |
|---|---|---|
| Main build workflow deleted Android/iOS folders and regenerated Android project | Critical | Fixed on stability branch; Run #37 passed |
| Feature CI had write permission, persistent checkout credentials, ZIP auto-apply and automatic source push | High | Fixed on stability branch; Run #37 passed |
| Main workflow self-check matched its own destructive-command pattern and required 2.2.1 on older main | High | Fixed on stability branch |
| Malformed pending queue was silently converted to empty, risking offline operation loss | Critical | Fixed; malformed content preserved and explicit error returned |
| Pending sync could use mutable current UID during async work | High | Source hardened to capture UID and bind queue/photo sync to that UID; device/account-switch tests open |
| OT persistence accepted invalid date/hour values | High | Central `OtEntryValidator` added and used in persistence/import utility; tests added; Run #37 passed |
| Realtime Database Rules were not tracked | High | UID-scoped template and Bengali deployment guide added; live deployment not verified |
| Storage example accepted broad `image/.*` content type | Medium | JPEG/PNG/WebP and 5 MiB template added; live deployment not verified |
| Release build uses debug signing | Critical for production | Open; production signing blocked |
| Test suite does not cover full offline/reboot/multi-account/device behavior | High | Open; CI tests pass but coverage is not comprehensive |
| Notification test and two-minute schedule | Medium | Implemented and compiled; actual delivery/idle behavior needs device verification |
| Backup/restore, widget, UI, PDF, notifications, account-switch flows | High | Further regression audit and physical-device verification open |

## Data compatibility

Existing Firebase paths remain unchanged:

- `users/{uid}/profile`
- `users/{uid}/ot/{yyyy_MM}/{day}`

No Firebase data migration or deletion was performed. No live Firebase Rules were published.

## CI evidence

Run #37 passed Analyze, unit/widget tests, Android embedding verification, Debug APK build/upload and release-mode APK build/upload on commit `993d4ff...`. See `TEST_REPORT.md`.

## Gate

**Production readiness: NO-GO.** Production signing, live Firebase Rules verification and physical-device/regression testing remain required.

## 2.2.2 Final Stability audit update

- Branch: `fix/ot-diary-v2.2.2-final-stability`
- Audited source commit: `0301f31abc05b0c92f755034e9c6bf62d5028671`
- App version: `2.2.2+5`; application ID remains `com.otdiary.app`.
- CI evidence: Feature Stability CI Run #75 and Main Build Run #134 both completed successfully on this source commit.

### Findings updated

- **FIXED AND VERIFIED BY CI:** Registration salary/allowance/OT-rate inputs reject invalid, negative and non-finite values instead of silently defaulting to zero; duplicate submit guard added.
- **FIXED AND VERIFIED BY CI:** Registration profile-save recovery uses a password-free draft bound to the authenticated UID and retries during subsequent login.
- **FIXED AND VERIFIED BY CI:** Profile photo is checked by JPEG/PNG/WebP binary signature and is limited to less than 5 MiB before local queue/upload.
- **FIXED AND VERIFIED BY CI:** Backup cloud completeness validates Profile, OT, monthly target and holiday shapes; pending operations are included and applied to the consolidated export; token/password-like profile fields are filtered.
- **FIXED AND VERIFIED BY CI:** Offline sync has bounded exponential retry, explicit status labels and a Permission Denied block until manual retry.
- **FIXED AND VERIFIED BY CI:** Monthly Target and Holiday use additive UID-scoped Firebase settings paths with durable queue writes and local migration.
- **FIXED AND VERIFIED BY CI:** Main Build Workflow aligns with Stability CI, checks package/version, and uploads Debug and debug-signed Release-mode artifacts without regenerating the Android project.
- **FIXED AND VERIFIED BY CI:** App version bumped to 2.2.2+5 with Android versionCode 5.

### Still open / not proven

- Backup/Restore concurrent-snapshot consistency and complete conflict/partial-restore UI need integration testing.
- Firebase Emulator rules tests were not run; Live Rules are **NOT DEPLOYED / NOT VERIFIED**.
- Physical-device tests for update compatibility, offline reboot/reconnect, notification delivery, photo upload, widget, export and restore are **NOT TESTED**.
- Production signing certificate match is **BLOCKED**; current Release-mode APK is debug-signed.
- No performance benchmark or two-device conflict test was run.

The previous reports did not provide a comparable numeric rating scale. Current provisional ratings are recorded in the Merge Readiness report; no unsupported rating increase is claimed.

## 2.2.3 production-readiness re-audit

- Branch: `fix/ot-diary-v2.2.3-production-readiness`
- Base: `fix/ot-diary-v2.2.2-final-stability`
- CI-validated source: `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`
- Run #116: PASS — Analyze, 18 Flutter tests, coverage, Debug and unsigned release-mode APK.
- Firebase Rules Emulator: 12 PASS, 0 FAIL.

| Finding | Severity | Current status |
|---|---|---|
| OT optimistic rollback used an already-mutated value | Critical | Fixed in source; CI PASS; injected DB-failure widget test absent |
| Rapid edit dropped during active save | High | Input lock and dirty-entry month guard; CI PASS |
| Retry timer owned by previous UID | High | UID-owned retry timer; device account-switch test NOT TESTED |
| Timed-out RTDB mutation could complete out of order | Critical | Removed non-cancelling write timeout; race test NOT TESTED |
| Storage Rules regex syntax invalid | Critical | Fixed; Emulator PASS |
| Leap day validation absent in Rules | High | Added; 2024/2025/2100 emulator cases PASS |
| Full backup/restore consistency/profile restore | High | PARTIALLY FIXED; integration/UI gaps remain |
| Production signing/update certificate match | Critical release gate | BLOCKED |
| Live Firebase Rules | Critical release gate | NOT DEPLOYED / NOT VERIFIED |
| Physical device/multi-device validation | High | NOT TESTED |

CI evidence does not substitute for device or live Firebase verification.


## 2.2.3.1 final correction re-audit

- Holiday calendar validation and deduplication corrected.
- Additive Target/Holiday local-cloud reconciliation; preserve false holiday tombstones.
- Selectable restore categories; Profile fields use missing-only setIfAbsent; offline OT uses UID-owned durable setIfAbsent queue.
- Removed non-cancelling RTDB/photo mutation timeouts.
- Android versionName 2.2.3.1 / code 7; valid Flutter SemVer 2.2.3+7.
- CI Run #168 on 84a593fe: Analyze/tests/coverage/Rules PASS; Debug APK build IN PROGRESS at report time. Safe Build #227: Rules PASS, Debug build IN PROGRESS, signing gate BLOCKED.
- Restore preview is backup-count/category preview, not full local-cloud conflict table; partial failure detail incomplete. Profile photo bytes excluded.
- pubspec.lock generated but not committed; npm lockfile absent. Live Rules/device tests/signing NOT VERIFIED.

**Production readiness: NO-GO.**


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


## Current release-candidate audit — 2026-12-21

- Branch/PR: `release/ot-diary-2.2.4-mainline-cleanup`, PR #7 (Draft, open, unmerged).
- Audited candidate commit: `22f67a2396600ab6d508a97c86006fd9438f2e31`.
- Application ID `com.otdiary.app`, version `2.2.4+8`, and existing Firebase data paths are retained in the candidate.
- Production Readiness CI `50708311469` and Safe APK Build `50708311466` both completed successfully. CI covered static analysis, Flutter tests, Firebase Rules Emulator, database integration, APK build and Android 11 emulator install/launch.
- No confirmed runtime defect was established by this source/CI review. CI is not a substitute for hands-on physical-device testing.
- Not yet verified on physical devices: interrupted restore, account switching/UID isolation, registration recovery, missing profile-photo recovery, legacy-data compatibility and two-device synchronization.
- Live Firebase Rules were not deployed or verified against the production Firebase project; no production data was changed.
- Release artifacts produced with the temporary CI test key are test-only and are not update-compatible with a differently signed installed app.

**Audit disposition: candidate CI green; production readiness remains NO-GO pending manual regression, live-rules review and permanent signing verification.**
