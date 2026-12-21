# OT Diary — Manual Device Regression Checklist

Run this checklist on a physical Android 15/16 device before production release. CI compilation and Firebase Emulator tests do not replace these checks.

## Install and update
- [ ] Install the current signed production build over the previously released app without uninstalling.
- [ ] Confirm the app retains the same application ID and existing local data.
- [ ] Confirm the release certificate matches the previously released certificate.
- [ ] Confirm the app launches and survives force-stop/relaunch.

## Authentication and account isolation
- [ ] Sign in to an existing account and verify its profile and OT history.
- [ ] Sign out and sign in to a second test account on the same device.
- [ ] Confirm no profile, OT, target, holiday, or photo data leaks between accounts.
- [ ] Confirm logout does not delete the previous account's local cache unexpectedly.

## OT and offline synchronization
- [ ] Add, edit, and delete an OT day while online.
- [ ] Repeat those operations in airplane mode.
- [ ] Close and reopen the app while offline; confirm pending changes remain visible.
- [ ] Restore connectivity and confirm the pending queue drains without duplicate or overwritten entries.
- [ ] Change the same OT day from a second test device and verify the documented conflict policy.

## Backup and restore
- [ ] Export a complete cloud backup and confirm the backup is marked complete.
- [ ] Export an offline/partial backup and confirm the warning is visible.
- [ ] Restore to a clean test account/device and compare OT, targets, holidays, and profile fields.
- [ ] Restore where cloud values already exist; confirm existing cloud values win.
- [ ] Confirm cloud holiday deletion tombstones are not resurrected.
- [ ] Interrupt a restore in a test environment and verify the retry/recovery instructions preserve data.

## Notifications, widgets, and Android 16 UI
- [ ] Grant/deny notification permission and verify both paths.
- [ ] Reboot the device and verify scheduled reminders behave as expected.
- [ ] Add/update/remove the home-screen widget.
- [ ] Check keyboard, dialogs, navigation bars, status bars, and content insets with Android 15/16 edge-to-edge behavior.
- [ ] Check large font scaling, Bengali text shaping, dark/light themes, and small-screen layouts.

## Evidence to attach to the release audit
- Device model and Android build/API level
- App version name and version code
- Release certificate SHA-256
- Test date and tester
- Pass/fail for every checklist item
- Screenshots/logs for any failure

Do not use a production account or real employee salary data for destructive restore/conflict tests. Use dedicated test accounts and disposable sample data.
