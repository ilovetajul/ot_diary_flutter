# Test Report — OT Diary 2.2.1

**Latest CI status: PASS**  
**Validated source commit:** `993d4ff505c3bdc18fd2ca51eb28e047ebb6eda2`  
**Workflow:** [Run #37 — Stability CI](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46134168864)

## Run #37 — 2026-11-28

| Step | Result |
|---|---|
| Checkout committed source only | PASS |
| Java 17 / Flutter 3.50.1 setup | PASS |
| Android SDK and NDK setup | PASS |
| Project identity/version verification | PASS |
| Dependency resolution | PASS |
| Launcher icon generation and verification | PASS |
| Flutter Analyze | PASS |
| Unit and widget tests | PASS |
| Android embedding check | PASS |
| Debug APK build and upload | PASS |
| Release-mode APK build and upload | PASS |

Run #37 completed with GitHub Actions conclusion `success`. All listed job steps completed successfully.

## Artifacts

- `OT-Diary-2.2.1-debug-apk` — uploaded, artifact ID `15259157139`, expires 2026-12-12.
- `OT-Diary-2.2.1-release-mode-debug-signed` — uploaded, artifact ID `15258917995`, expires 2026-12-12.

The artifact ZIPs were retrieved and extracted. Each contained one APK; both APK files were confirmed to be ZIP-based Android packages containing `AndroidManifest.xml` and `classes.dex`.

SHA-256:
- Debug APK: `baf1c31290ba2f4211ed73ca19ea0a6aa2bdf903230e18575627ecd2787e63b0`
- Release-mode APK: `aa097b9e881caf66e7fcc2ca879c4b2c527cc924047bbcdb095f95c0cacec7f1`

## Interpretation and limitations

- CI PASS confirms static analysis, automated tests and both APK build tasks passed on this commit.
- Release-mode APK is **debug-signed**, not production-signed. Do not distribute it as a production release.
- APK archive structure was checked; signing certificate identity was not independently verified with `apksigner`.
- No physical Android device test was performed by CI.

## Still outstanding

- Install/update test on the user's Android phone; verify package identity and signing continuity.
- Verify immediate and two-minute scheduled notifications on-device, including notification permission and battery/idle behavior.
- Test offline queue persistence after force-stop/reboot, reconnection, conflict handling and account switching.
- Test backup/restore, PDF/CSV export, widget and profile-photo flows on-device.
- Verify Firebase Rules in Firebase Console/Rules Simulator.
- Configure private production signing and verify the release certificate.

## 2.2.2 final stability CI evidence

Tested source commit: `0301f31abc05b0c92f755034e9c6bf62d5028671`

- Feature Stability CI Run #75: **PASS**
- Main Build Workflow Run #134: **PASS**
- Flutter Analyze: PASS
- Unit/Widget Tests: PASS
- Android embedding check: PASS
- Debug APK build and artifact upload: PASS
- Release-mode APK build and artifact upload: PASS

New unit coverage includes registration numeric validation, profile-photo signature/size validation, backup cloud-structure completeness, settings structure and UID-mismatched pending-operation metadata.

**NOT TESTED:** Firebase Emulator rules, live Firebase deployment, real phone install/update, reboot/offline/reconnect/account-switch, notification delivery, camera/photo upload, widget refresh, PDF/CSV, full Backup/Restore and multi-device conflict.

## 2.2.3 CI verification

Validated source commit: `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`

Production Readiness CI [Run #116](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46402153580) — PASS:
- Flutter Analyze: PASS
- Flutter unit/widget tests: **18 PASS**
- `flutter test --coverage`: PASS; coverage file uploaded, no coverage percentage claimed
- Android embedding check: PASS
- Debug APK build/upload: PASS
- Release-mode unsigned test APK build/upload: PASS
- Firebase Rules Emulator: **12 PASS, 0 FAIL**

No physical Android device or Live Firebase Rules were tested.


## 2.2.3.1 current-source CI

Source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e. Run #168: Analyze PASS; Flutter tests PASS; coverage generation PASS; Firebase Rules Emulator PASS. Debug APK build IN PROGRESS at report time. Safe Build #227: Rules PASS, Debug build IN PROGRESS, production signing gate not yet completed. No current-head APK artifact/SHA claimed.


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

Artifacts: [Debug APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201) · [Unsigned release-mode APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362) · [pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708) · [Coverage](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094).

Safe Build Run #227 failed only at the explicit Production release gate: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were built/uploaded. No production-signed APK was created. This evidence is for source commit 84a593fe; later report-only commits have fresh CI pending.
