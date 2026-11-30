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
