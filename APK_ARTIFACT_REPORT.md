# APK Artifact Report — OT Diary 2.2.1

Source commit: `993d4ff505c3bdc18fd2ca51eb28e047ebb6eda2`  
Workflow: [Run #37 — Stability CI](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46134168864)

## Debug APK

- Artifact: `OT-Diary-2.2.1-debug-apk`
- Artifact ID: `15259157139`
- APK member: `app-debug.apk`
- APK size: 177,651,468 bytes
- SHA-256: `baf1c31290ba2f4211ed73ca19ea0a6aa2bdf903230e18575627ecd2787e63b0`

## Release-mode APK (debug-signed)

- Artifact: `OT-Diary-2.2.1-release-mode-debug-signed`
- Artifact ID: `15258917995`
- APK member: `app-release.apk`
- APK size: 69,081,457 bytes
- SHA-256: `aa097b9e881caf66e7fcc2ca879c4b2c527cc924047bbcdb095f95c0cacec7f1`

Both artifact ZIPs were downloaded and extracted; each APK is structurally readable as an Android package with `AndroidManifest.xml` and `classes.dex`.

**Important:** The release-mode APK uses the debug signing configuration. It is not a production-signed release. The APK files' signatures/certificate were not independently checked with Android `apksigner`; CI reports the configured signing limitation.

Artifacts expire on 2026-12-12. Download them from the Run #37 page before expiry.

## 2.2.2+5 CI artifacts

Main Build Run #134 (PASS):
- Debug APK: [Download artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46368244366/artifacts/15353302901) — 98,149,606 bytes.
- Release-mode debug-signed APK: [Download artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46368244366/artifacts/15353467714) — 35,548,724 bytes.

Feature Stability Run #75 (PASS):
- Debug APK: [Download artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46368244363/artifacts/15352998561).
- Release-mode debug-signed APK: [Download artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46368244363/artifacts/15353104012).

Artifacts expire 2026-12-14. These are test artifacts; do not uninstall the existing app before backing up data. Signing certificate compatibility was not verified.

## 2.2.3 artifacts — CI Run #116

Source commit: `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`

- Debug APK: [Download artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46402153580/artifacts/15369997559) — ID `15369997559`, 98,166,877 bytes.
- Release-mode **unsigned test APK**: [Download artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46402153580/artifacts/15371721346) — ID `15371721346`, 35,576,673 bytes. Not production signed; do not install over an existing app.
- Resolved `pubspec.lock` artifact: [Download artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46402153580/artifacts/15371310687) — generated/uploaded by CI but not tracked in repository.
- Coverage: [Download artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46402153580/artifacts/15370616313) — ID `15370616313`.

Artifacts retain for 14 days (expected expiry 2026-12-14). Run #116 completed success.


## 2.2.3.1 current build

Android versionName 2.2.3.1/code 7; Flutter SemVer 2.2.3+7; app ID unchanged. Run #168 and Safe Build #227 Debug APK steps were IN PROGRESS at report time. No current-head artifact link/SHA claimed. Unsigned release-mode APK is not production/update compatible.


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

- [Debug APK artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201)
- [Unsigned release-mode test APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362)
- [Resolved pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708)
- [Coverage report](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094)

Safe Build Run #227 failed only at `Production release gate`: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were uploaded; no production-signed APK was created. This evidence is for source commit 84a593fe; later report-only commits have fresh CI pending.
