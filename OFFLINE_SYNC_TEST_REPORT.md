# Offline Sync — 2.2.2

## Implemented and CI verified

- Existing UID-scoped durable queue retained.
- Bounded exponential retry (1, 2, 4… up to 64 seconds).
- Sync state distinguishes Saved on Device, Waiting to Sync, Syncing, Synced, Sync Failed and Permission Denied.
- Permission Denied stops automatic retry; manual retry can clear the block.
- Target/Holiday writes use UID-scoped settings paths and durable queue operations.
- Unit/Widget CI PASS on Run #75; Main Build Run #134 PASS.

## NOT TESTED

Offline save/edit/delete across force-stop/reboot, reconnect, account switch, two-device conflict, actual Firebase permission denied/timeout and pending profile photo retry were not tested against Firebase Emulator or a physical device.

Status: **Code and CI verified; integration/device reliability NOT TESTED**.

## 2.2.3 update

Source commit `afa9e60b27a83bf23975cc95a4280b3c8226ea7a` passed Run #116 (18 Flutter tests, Analyze, Debug and unsigned release-mode builds; Firebase Rules Emulator 12/12).

Additional source changes:
- Retry timer ownership follows UID.
- RTDB mutations are awaited in worker order without non-cancelling write timeouts.
- OT rollback restores the last persisted value; input locks during save and dirty entries commit before month switch.

These are source/CI verified, not real offline integration evidence. Force-stop/reboot, reconnect, account switch, photo upload race and two-device conflict remain NOT TESTED.


## 2.2.3.1 update

Offline OT restore queues UID-owned setIfAbsent operations and preserves local values. Target/Holiday restore queues idempotent settings; restore requires no pre-existing pending queue. Profile fields use field-level setIfAbsent. RTDB/photo mutations are awaited without non-cancelling timeouts.

Run #168 Analyze/tests/coverage/Rules PASS; APK build IN PROGRESS. Force-stop/reboot/reconnect/account-switch/two-device tests NOT TESTED.


## Final CI confirmation — source commit 84a593fe3abf923f50d1f07596f9682f4b9d965e

Run #168 completed SUCCESS: Analyze PASS; 20 Flutter tests PASS; coverage PASS; Firebase Rules Emulator 12 PASS/0 FAIL; Android embedding PASS; Debug APK and unsigned release-mode APK build/upload PASS.

Artifacts: [Debug APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386113201) · [Unsigned release-mode APK](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15385663362) · [pubspec.lock artifact](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386721708) · [Coverage](https://github.com/ilovetajul/ot_diary_flutter/actions/runs/46433897559/artifacts/15386697094).

Safe Build Run #227 failed only at the explicit Production release gate: missing private keystore or matching certificate verification. Debug and unsigned release-mode artifacts were built/uploaded. No production-signed APK was created. This evidence is for source commit 84a593fe; later report-only commits have fresh CI pending.
