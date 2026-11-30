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
