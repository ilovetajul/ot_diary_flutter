# Merge Readiness — OT Diary 2.2.1

**Decision: NO-GO for production merge/release**

## Latest verified status

- Working branch: `fix/ot-diary-v2.2.1-stability`
- CI-validated source commit: `993d4ff505c3bdc18fd2ca51eb28e047ebb6eda2`
- Run #37: PASS — Analyze, unit/widget tests, Android embedding, Debug APK and release-mode APK build/upload.
- APK artifacts were uploaded and inspected; the release-mode APK is debug-signed.

## Remaining blocking items

- Production signing must be configured with a private keystore and verified certificate.
- Firebase Realtime Database and Storage Rules must be reviewed, published and tested; repository templates are not live deployment.
- Physical-device tests are required for update/install, notification scheduling, offline queue/reboot, account switching, backup/restore, widget and export.
- Add automated regression coverage for critical queue/account-isolation paths.
- Complete final code/security audit after device tests.

The existing `main` branch and base feature branches remain unchanged. Do not merge until the blockers pass and the user explicitly authorizes merge.

## 2.2.2 final stability gate

- Stability CI Run #75: PASS
- Main Build Run #134: PASS
- Source commit tested: `0301f31abc05b0c92f755034e9c6bf62d5028671`
- Version: 2.2.2+5
- Debug and Release-mode artifacts uploaded; Release-mode artifact is debug-signed.
- Branch: `fix/ot-diary-v2.2.2-final-stability`
- PR target: `fix/ot-diary-v2.2.1-stability`; no merge performed.

### Production decision: NO-GO

Blocking gates: Live Firebase Rules deployment/verification, Emulator Rules tests, physical-device regression tests, production signing certificate match, old APK update compatibility, full Backup/Restore integrity and multi-device sync tests.

### Provisional ratings (10-point scale)

| Area | Rating | Evidence / limitation |
|---|---:|---|
| UI/UX | 7 | Existing UI; no device review in this patch |
| OT Calculation | 8 | Existing tests plus CI |
| Offline Reliability | 6 | Queue/retry code; reboot/integration tests pending |
| Firebase Sync | 5 | UID-scoped paths; Emulator/live verification pending |
| Backup/Restore | 6 | Shape/queue validation; conflict/partial restore tests pending |
| Authentication | 7 | Input validation and UID-bound recovery; device tests pending |
| Profile Photo | 6 | Signature/size validation; actual upload/device tests pending |
| Notification | 6 | CI only; delivery/reboot NOT TESTED |
| Widget | 6 | CI only; device refresh NOT TESTED |
| Firebase Security | 4 | Rules templates only; NOT DEPLOYED / NOT VERIFIED |
| Performance | 6 | No benchmark |
| Code Quality | 7 | Analyze PASS |
| Testing | 6 | Unit/Widget PASS; integration/device tests missing |
| CI/CD | 8 | Both workflows PASS |
| Signing | 2 | Debug-signed only |
| Production Readiness | 3 | NO-GO |

Previous reports did not use this numeric scale, so a numeric before/after comparison cannot be substantiated.

## 2.2.3 production-readiness status

- Working branch: `fix/ot-diary-v2.2.3-production-readiness`
- Base: `fix/ot-diary-v2.2.2-final-stability`
- Source CI commit: `afa9e60b27a83bf23975cc95a4280b3c8226ea7a`
- Production Readiness CI Run #116: PASS (Analyze, 18 Flutter tests, coverage, Debug and unsigned release-mode APK).
- Firebase Rules Emulator: 12 PASS / 0 FAIL.
- Main Build Run #175: separately checking production signing gate.
- Live Rules: NOT DEPLOYED / NOT VERIFIED.
- Physical device, multi-device, reboot/offline/reconnect and full restore integration: NOT TESTED.
- `pubspec.lock` generated as CI artifact but not tracked in repository.

**Production decision: NO-GO.** Do not merge/deploy until release gates are verified and user approval is given.


## 2.2.3.1 correction gate

PR #4 OPEN, NOT MERGED; base fix/ot-diary-v2.2.2-final-stability. Source head at report: 84a593fe3abf923f50d1f07596f9682f4b9d965e. Run #168 Analyze/tests/coverage/Rules PASS; APK build IN PROGRESS. Safe Build #227 Rules PASS, Debug build IN PROGRESS; signing blocked. Live Rules NOT VERIFIED; device/offline/reboot/two-device tests NOT TESTED. pubspec.lock generated but not committed; npm lock absent. Full conflict table/partial failure detail incomplete.

**NO-GO. Do not merge or deploy.**


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

- [Debug APK artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201)
- [Unsigned release-mode test APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362)
- [Resolved pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708)
- [Coverage report](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094)

Safe Build Run #227 failed only at `Production release gate`: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were uploaded; no production-signed APK was created. This evidence is for source commit 84a593fe; later report-only commits have fresh CI pending.


## Current release-candidate status — 2026-12-21

- Candidate branch: `release/ot-diary-2.2.4-mainline-cleanup`.
- Candidate commit before this documentation/workflow update: `22f67a2396600ab6d508a97c86006fd9438f2e31`.
- PR #7 is OPEN, DRAFT and NOT MERGED; `main` remains unchanged.
- Production Readiness CI run `50708311469` and Safe APK Build run `50708311466` completed successfully on the candidate commit. Analyze, Flutter tests, Firebase Rules Emulator, database integration, release-mode APK build, and Android 11 install/launch checks passed.
- CI success does not establish live Firebase Rules deployment, physical-device regression coverage, or production signing.
- The Safe APK Build currently creates split ABI APKs and uploads them together. A separate ARM64 artifact is being added; it must be verified in a fresh run before a download link is advertised.
- Production signing and signed AAB remain BLOCKED until the permanent signing identity and matching certificate are securely configured and verified. The disposable CI test key is not a Play Store upload key.
- Outstanding manual checks: interrupted restore, UID/account isolation, registration recovery, profile-photo missing-file recovery, old-data compatibility and two-device sync.

**Decision: NO-GO for merge/Play Store release at this time.** Keep this PR in Draft until remaining release gates are reviewed and explicitly approved.
