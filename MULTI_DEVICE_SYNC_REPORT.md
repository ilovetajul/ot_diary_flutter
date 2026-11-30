# OT Diary 2.2.3 — Multi-device Sync Report

## Implemented
- UID-scoped settings paths and pending queue operations.
- Holiday deletion tombstones preserve false values so stale devices do not recreate deleted dates during legacy migration.
- `setIfAbsent` uses a Firebase transaction.
- Sync worker checks captured UID and queue operation equality before removing an acknowledged operation.
- Retry timer ownership follows the current UID.
- RTDB mutations are awaited in order rather than using non-cancelling timeout that could allow late stale writes.

## CI evidence
- Firebase Rules Emulator: 12 PASS, 0 FAIL.
- Flutter unit/widget CI: 18 PASS.

## Not tested
- Two physical devices editing the same OT date/target concurrently.
- Stale device after holiday deletion.
- Offline migration/restart, account switch during active write, server timeout/late completion.
- Live Firebase Rules.

The code uses tombstones and non-destructive restore, but a complete versioned server conflict policy and two-device test evidence are not established.

**Multi-device reliability: NOT TESTED; release gate open.**


## Final correction evidence

Source code now uses UID-owned setIfAbsent restore queues and avoids non-cancelling mutation timeouts. Run #168 Analyze, 20 Flutter tests, coverage and 12 Firebase Rules Emulator tests PASS; Debug/unsigned release-mode APKs built. These are CI source tests only. Two-device, account-switch, reboot and reconnect scenarios remain NOT TESTED.
