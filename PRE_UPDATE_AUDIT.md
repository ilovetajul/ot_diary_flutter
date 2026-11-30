# OT Diary 2.2.3 — Pre-update Audit

**Audit date:** 2026-11-30  
**Repository:** `ilovetajul/ot_diary_flutter`  
**Requested working branch:** `fix/ot-diary-v2.2.3-production-readiness`  
**Base branch:** `fix/ot-diary-v2.2.2-final-stability`  
**Base commit:** `8601dea5fa1a875cb7a51b9919ee142fe456bb20`  
**Branch head at audit start:** `bdfa7cd3d2490a71e891b88b8cff13a63ca84aab`  
**App identity target:** `com.otdiary.app` / Firebase project `ot-diary-flutter`  
**Target version:** `2.2.3+6`

## Branch and main safety snapshot

The requested branch already existed before this execution. It was not recreated or reset. It contained 29 commits ahead of the base and no PR yet; source changes were already present and are being audited rather than overwritten.

At the start of this audit:
- `main` HEAD: `429b6b62cc3c07cd51314f16dc1ebf6dc33f80c6`
- `main` tree SHA: `10dc48f8d8a502b2ca9d62e7c6736706e10c8d52`
- Base branch tree SHA: `499e72a9243e613ae8d722e2e06dfe5cde9ec56a`
- No writes were made to `main`.

## Previous 2.2.2 findings — initial disposition

| Finding | Severity | 2.2.2 evidence/status | 2.2.3 re-audit status |
|---|---|---|---|
| Destructive Android regeneration in build workflow | Critical | Fixed on 2.2.2 stability branch; prior CI passed | Recheck current workflow; not independently re-run yet |
| CI write permission / persistent checkout credentials / ZIP auto-apply | High | Hardened in 2.2.2 | Current workflow has read-only permission and checkout credentials disabled; review ongoing |
| Malformed pending queue silently emptied | Critical | Preserved with explicit error in 2.2.2 | Recheck new journal/queue paths and failure tests |
| UID isolation for pending sync/photo work | High | Source hardened in 2.2.2; device/account-switch tests open | Partially fixed; account-switch integration NOT TESTED |
| OT validation (0–24 hours) | High | Validator added; prior CI passed | Fixed in source; regression CI pending |
| Firebase Rules not tracked | High | Rules templates and guide added | Emulator test currently FAILS due Storage Rules regex syntax; syntax correction committed, rerun pending |
| Broad Storage MIME rule | Medium | JPEG/PNG/WebP and size constraints added | Rules verification pending |
| Release APK debug-signed | Critical for production | Production signing blocked in 2.2.2 | BLOCKED until matching private signing certificate is available |
| Full offline/reboot/multi-device coverage | High | Unit/widget CI only; device/integration open | NOT TESTED |
| Backup/restore conflict and partial failure | High | Shape validation added; full consistency tests open | PARTIALLY FIXED; integration NOT TESTED |
| Notification/widget/photo/export real-device reliability | High/Medium | CI/compile only | NOT TESTED |

## 2.2.3 branch changes already present at audit start

GitHub comparison from base to the existing branch showed changes in:
- `.github/workflows/build.yml`
- `.github/workflows/feature-ci.yml`
- `android/app/build.gradle`
- `database.rules.json`
- `firebase.json`
- `lib/screens/home_screen.dart`
- `lib/services/database_service.dart`
- `lib/services/extra_tools.dart`
- `storage.rules`
- `package.json`
- `test/firebase_rules_test.mjs`
- `pubspec.yaml`

The branch includes version 2.2.3+6 and a production signing configuration that avoids debug-signing fallback. A CI run for the branch head was in progress at audit time.

## Immediate blocking finding

The first 2.2.3 CI attempt failed in the Firebase Rules Emulator job because `storage.rules` used JavaScript-style regex literals (for example `/^avatar\.(jpg|png|webp)$/`) that Firebase Storage Rules did not parse. The exact error included **“Unexpected 'avatar' in storage.rules:8”** and token errors for the regex literal.

A source fix was committed on the requested branch:
- Commit: `e7bfe87aa32daa8940ecb78c4e093977def724f5`
- Change: replace regex literals with Storage Rules `String.matches()` pattern strings using `[.]` for the dot.
- Verification update: the corrected Storage Rules passed Emulator CI Run #116 (12 PASS, 0 FAIL) on source commit `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`.

## Gate at pre-audit

**PRODUCTION READINESS = NO-GO.** Critical source and test review remains in progress; Firebase Rules Emulator validation failed on the earlier head; live Rules are not deployed/verified; production signing key/certificate is not available to this audit; physical-device and multi-device tests have not been performed.

## Post-audit verification update — 2026-11-30

Latest source reviewed and CI-validated: `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`.

The initial Storage Rules syntax finding was fixed in `e7bfe87aa32daa8940ecb78c4e093977def724f5`. Firebase Rules Emulator tests subsequently passed in Production Readiness CI Run #116: **12 PASS, 0 FAIL**, including unauthenticated/foreign UID denial, valid/invalid OT values, leap-day validation, monthly targets, holiday tombstones, and profile-photo ownership/MIME/size checks.

Additional source fixes:
- OT rollback captures the last persisted value before optimistic edits.
- OT inputs lock during save/reset and dirty values commit before month change.
- Sync retry timer ownership follows UID.
- RTDB mutations are awaited in worker order without non-cancelling Future.timeout.

Run #116 completed successfully:
- Flutter Analyze: PASS
- Flutter unit/widget tests: **18 PASS**
- `flutter test --coverage`: PASS; coverage artifact generated (percentage not measured)
- Android embedding: PASS
- Debug APK build/upload: PASS
- Release-mode unsigned test APK build/upload: PASS
- Firebase Rules Emulator: **12 PASS, 0 FAIL**

Remaining: production signing BLOCKED; Live Rules NOT DEPLOYED / NOT VERIFIED; device and two-device tests NOT TESTED; full restore UI/integration and consistent cloud/local snapshot not proven; `pubspec.lock` generated/uploaded as CI artifact but not committed; no performance benchmark.

**Production readiness remains NO-GO.**


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

Artifacts: [Debug APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201) · [Unsigned release-mode APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362) · [pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708) · [Coverage](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094).

Safe Build Run #227 failed only at the Production release gate: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were uploaded; no production-signed APK was created. Current report-only branch head has fresh CI pending.
