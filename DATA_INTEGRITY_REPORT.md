# OT Diary 2.2.3 — Data Integrity Report

## Verified source/CI changes
- OT optimistic rollback captures the persisted value before first edit and restores it on invalid input or local save failure.
- Save/reset locks prevent input edits during persistence; dirty input commits before month navigation.
- Local SharedPreferences transaction journal snapshots UID-scoped data and pending queue; recovery is implemented in source.
- Pending queue corruption is preserved and returns an explicit error rather than being silently emptied.
- Backup validates cloud Profile/OT/settings shape, includes pending operations, filters credential-like profile keys and applies pending operations to the consolidated export.
- Restore uses non-destructive missing-OT transactions and merge behavior for monthly targets/holidays.

## Evidence
- Production Readiness CI Run #116: PASS.
- Flutter tests: 18 PASS.
- Firebase Rules Emulator: 12 PASS, 0 FAIL.

## Limitations / open
- SharedPreferences journal is a recoverable multi-key protocol, not a true single storage-engine atomic transaction.
- Snapshot is not proven consistent against simultaneous cloud writes and local edits.
- Detailed restore preview/result summary and full Profile/Salary/Allowance/OT Rate restore choices are not fully verified.
- Backup JSON does not embed profile-photo bytes; photo backup is partial when original file is not included.
- Force-stop/reboot, race injection, restore partial failure and multi-device conflict tests: NOT TESTED.

**Data integrity: PARTIALLY VERIFIED. Production NO-GO.**


## 2.2.3.1 correction

- OT offline restore uses UID-owned durable setIfAbsent; cloud values are not overwritten.
- Targets preserve local values when cloud is missing; cloud values rebuild missing local cache.
- Holiday restore deduplicates, queues local dates missing in cloud and respects false tombstones.
- Profile restore queues missing fields only; sensitive fields/photo bytes excluded.
- SharedPreferences journal remains recoverable multi-key protocol, not atomic DB transaction.
- Run #168 Analyze/tests/coverage/Rules PASS; APK build IN PROGRESS. Crash/partial-failure/multi-device tests NOT TESTED.

Status PARTIALLY VERIFIED; production NO-GO.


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
