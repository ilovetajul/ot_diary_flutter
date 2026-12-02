# Security Audit — OT Diary 2.2.1

**Status:** Preliminary source/configuration review; live Firebase configuration not verified  
**CI-validated source commit:** `993d4ff505c3bdc18fd2ca51eb28e047ebb6eda2`

## High severity

1. **Production signing is blocked.** `android/app/build.gradle` uses `signingConfigs.debug` for the release build. The release-mode APK built successfully in Run #37 but is debug-signed; it is only for test installation.
2. **Realtime Database Rules must be published and verified.** The app stores data below `users/{uid}`. The repository's `database.rules.json` is a UID-matching template, not proof of deployed rules.
3. **Account isolation needs live-rule and multi-account tests.** Source-side queue/sync UID binding was hardened, but live Rules and physical account-switch behavior remain unverified.

## Medium severity

- Storage template restricts profile uploads to JPEG/PNG/WebP and less than 5 MiB, with authenticated UID ownership. Existing live rules were not inspected or changed.
- Firebase client API keys are client configuration, not server credentials; restrict APIs appropriately and enforce access through Firebase Authentication and Rules.
- Malformed pending queue data is preserved and reports an error rather than being silently cleared.

## CI and credentials

- Feature CI uses `permissions: contents: read`.
- Checkout uses `persist-credentials: false`.
- CI consumes committed source only; it does not auto-apply ZIP patches or push source.
- No private keystore or signing secret was committed.
- Run #37 passed the CI security/build workflow, but this is not a penetration test or Firebase Rules simulation.

## Required before production

- Review and publish database/storage Rules in Firebase Console.
- Use Rules Simulator for unauthenticated and cross-UID access.
- Verify existing app signing certificate and configure private release signing.
- Complete account-switch, offline queue, restore and device regression tests.

**Security gate: NO-GO until the above is verified.**

## 2.2.2 final stability security update

- Application ID and Firebase project/path identity preserved.
- Registration recovery draft stores profile fields only; password is never stored in the draft.
- Backup profile fields matching password/token/secret/credential/auth are filtered.
- Pending operation backup metadata is UID/path checked during restore validation.
- Target/Holiday queue paths are generated under the current user's `users/{uid}/settings/` node.
- Profile photo is signature-checked and limited to <5 MiB before queue/upload.
- Main/Feature workflows use `contents: read` and checkout with `persist-credentials: false`; no ZIP auto-apply or source auto-push.
- Main branch tree was verified identical to its pre-accidental-commit tree after an unintended file was immediately removed; history retains the add/remove commits but there is no net file-tree change.

**NOT DEPLOYED / NOT VERIFIED:** Firebase Realtime Database and Storage Rules were not deployed to the live project and Emulator Rules tests were not executed. No live Firebase test data was written.

**BLOCKED:** Production keystore/certificate matching is not available. APKs are debug-signed test artifacts, not production releases.

## 2.2.3 security verification update

- Source commit: `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`.
- Firebase Rules Emulator Run #116: **12 PASS, 0 FAIL** across unauthenticated/own/foreign UID, OT/leap-date, target/holiday and Storage ownership/MIME/size cases.
- Storage Rules syntax was corrected after the initial emulator failure.
- Workflows use `permissions: contents: read` and checkout with `persist-credentials: false`.
- Production signing/certificate is not verified; release gate BLOCKED.
- Live Firebase Rules remain **NOT DEPLOYED / NOT VERIFIED**. Emulator results do not prove live rules.
- No production Firebase data was written.

Security status: **PARTIALLY VERIFIED; production NO-GO.**


## 2.2.3.1 correction

UID-bound field-level profile restore, sensitive-field filtering, durable setIfAbsent OT restore and no non-cancelling RTDB/photo mutation timeout. Run #168 Emulator Rules PASS. CI remains contents:read and checkout credentials disabled; no secrets committed.

BLOCKED: production signing/live Rules. NOT TESTED: device, account-switch, reboot/offline/two-device. PARTIALLY VERIFIED; production NO-GO.


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

Artifacts: [Debug APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201) · [Unsigned release-mode APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362) · [pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708) · [Coverage](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094).

Safe Build Run #227 failed only at the explicit Production release gate: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were built/uploaded. No production-signed APK was created. This evidence is for source commit 84a593fe; later report-only commits have fresh CI pending.


## 2.2.4 source audit update — 2026-12-02

- Reviewed the current Realtime Database and Storage Rules source, CI permissions, release-signing workflow, backup export filtering, and UID-scoped restore paths.
- Realtime Database source rules deny root access and scope each user's data to the authenticated matching UID. Profile fields, OT hours/calendar dates, monthly targets, and holiday records have validation rules.
- Storage source rules scope profile images to the matching UID and restrict accepted filenames, declared MIME types, and uploads to under 5 MiB. The rules validate declared content type, not the binary image signature; client-side signature checks are not a substitute for server-side byte inspection against a malicious client.
- Firebase Rules Emulator job on CI Run #46934329035: **PASS** (13/13 checks). This is emulator evidence only.
- CI workflows use read-only repository permissions and checkout with persisted credentials disabled. No private signing material is stored in source.
- Safe APK Build Run #46931082626 reported production signing **BLOCKED** because the required signing secrets were unavailable; certificate verification was skipped and the uploaded release-mode APK is unsigned.
- Android integration/Backup-Restore emulator tests are not yet verified. The previous run failed before any test assertion ran; the current run adds VM-service/Android logcat diagnostics and is still in progress.
- Physical-device validation is not possible in CI and remains pending on a separate test Android device.
- Live Firebase Rules have not been deployed or independently inspected. No production data was changed.

**Current security decision: PARTIALLY VERIFIED — production release remains NO-GO** until Android integration/regression, physical-device validation, live Firebase Rules verification, and matching production certificate signing are complete.
