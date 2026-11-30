# Backup & Restore Integrity — 2.2.2

## Verified by source review and CI

- Backup is marked complete only when cloud Profile, OT and present Settings structures pass validation.
- Empty cloud root or malformed required structure is not marked complete.
- Local month cache is merged without replacing existing cloud values.
- Pending queue operations are included in the export and applied to the consolidated Profile/OT/Target/Holiday data.
- Profile backup removes keys matching password/token/secret/credential/auth.
- Restore validation rejects pending-operation metadata whose path is outside the requested UID.
- Unit tests cover empty/malformed cloud structure, valid Profile/OT, invalid day/hours, target/holiday structure and foreign UID pending path.
- CI: Run #75 PASS and Run #134 PASS.

## NOT TESTED / OPEN

- Consistent snapshot during concurrent Sync/edit was not tested under a race.
- Full restore conflict preview, repeated restore, partial failure counts, account switch during restore and restore-to-cloud queue behavior need integration tests.
- Backup/Restore on a real phone and old data migration: NOT TESTED.

Status: **PARTIALLY VERIFIED**; not a production integrity sign-off.

## 2.2.3 update

Run #116 passed 18 Flutter tests and generated coverage; unit tests validate backup shape, OT/date constraints, target/holiday structure and foreign UID pending-operation rejection.

Source review confirms cloud snapshot validation, local cache merge, pending-operation inclusion/application, sensitive profile-field filtering, and non-destructive missing-OT restore with target/holiday merge. This is not an atomic cross-cloud/local snapshot.

NOT TESTED / OPEN:
- Concurrent snapshot during sync/edit.
- Recovery snapshot, restore preview and detailed result counts.
- Full Profile/Salary/Allowance/OT Rate restore choices.
- Profile-photo bytes are not embedded in backup JSON.
- Partial restore failure, repeated restore, account switch and physical-device backup/restore.

Status: PARTIALLY VERIFIED; not a production integrity sign-off.


## 2.2.3.1 update

Restore UI previews backup counts and selects Profile, Targets, Holidays and OT. Result summary shows queued/restored counts and pending sync. Profile is missing-only; OT/settings are additive/setIfAbsent; holiday duplicates/tombstones are handled safely. Offline OT queue is durable.

OPEN: no complete local-cloud conflict table; per-record failure/rollback summary incomplete; photo bytes not in JSON; force-stop/reboot/account-switch/partial-failure tests NOT TESTED. Run #168 Analyze/tests/coverage/Rules PASS; APK build IN PROGRESS. PARTIALLY VERIFIED.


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
