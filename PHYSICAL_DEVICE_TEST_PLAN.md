# OT Diary 2.2.4 — Physical Android Device Test Plan

## Purpose and safety

Run this plan on the owner's Android phone after the old app has been uninstalled and any required local data has been backed up. A new signing identity has been generated for fresh installation; it is NOT compatible with an old installation signed by a different certificate. Do not distribute this replacement-signed build as an in-place update to other existing installs. Use a dedicated test account and do not use real payroll/profile data or production Firebase data for destructive tests.

Record the device model, Android version, app version, test account UID (not credentials), date, and each result as PASS / FAIL / BLOCKED.

## Before testing

- [ ] Confirm the APK came from the latest approved GitHub Actions run.
- [ ] Confirm the old app was intentionally uninstalled and required local data was backed up first. If other users still have the old app, do not give them this replacement-signed APK as an update.
- [ ] Confirm internet access and automatic date/time.
- [ ] Create a dedicated Firebase test account.
- [ ] Keep a copy of any test backup outside the phone.
- [ ] Do not share passwords, OTPs, keystore files, or private signing material in screenshots or chat.

## Test cases

### A. Install and launch
- [ ] Install the signed ABI-matching release APK on the clean Android 11+ test device after CI certificate verification passes. Before signing secrets are configured, use the debug APK only for a temporary install/launch check.
- [ ] App opens without crash or blank screen.
- [ ] Login with the dedicated test account.
- [ ] Confirm the expected profile and OT screen appear.

### B. Online OT save and reload
- [ ] Add one test OT entry for a date.
- [ ] Navigate away and return to the month.
- [ ] Force-close and reopen the app.
- [ ] Confirm the entry remains unchanged.
- [ ] Confirm the app reports successful cloud synchronization.

### C. Offline-first behaviour
- [ ] Turn on Airplane Mode.
- [ ] Add a different OT entry and edit another test date.
- [ ] Confirm both changes remain visible after force-close/reopen.
- [ ] Confirm the app reports that sync is pending rather than falsely reporting success.
- [ ] Restore internet access.
- [ ] Wait for sync completion and confirm the entries remain correct.

### D. Backup and restore
- [ ] Create a backup containing test OT entries, profile fields, monthly targets, and holidays.
- [ ] Confirm the export does not contain password, access-token, or refresh-token fields.
- [ ] Restore the backup into a clean test account/device only where the app's UID rules allow it.
- [ ] Confirm restored OT, target, holiday, and profile values.
- [ ] Repeat with an already-existing cloud value and confirm the cloud-authoritative value is reflected in the local cache.
- [ ] Confirm the restore summary counts restored, already-present, queued, and skipped items accurately.

### E. Account isolation
- [ ] Sign in as test account A and create an offline pending change.
- [ ] Sign out, then sign in as test account B.
- [ ] Confirm account B cannot see account A's profile, OT, target, holiday, or queued changes.
- [ ] Reconnect account A and confirm only account A's pending change synchronizes.

### F. Validation and profile photo
- [ ] Confirm invalid OT values and impossible calendar dates are rejected.
- [ ] Confirm monthly target limits are enforced.
- [ ] Confirm an allowed profile photo uploads and displays.
- [ ] Confirm invalid file types and oversized images are rejected with a clear message.

### G. Recovery and stability
- [ ] Reboot the test phone while signed in.
- [ ] Confirm local OT data and pending queue survive.
- [ ] Reopen the app several times and check for crashes or duplicate entries.
- [ ] Check that a failed sync can recover after network access returns.

## Result sheet

| Area | Result | Notes / evidence |
|---|---|---|
| Install and launch | BLOCKED | Awaiting signed ABI APK and owner device test |
| Online OT save/reload | BLOCKED | |
| Offline-first save | BLOCKED | |
| Reconnect and sync | BLOCKED | |
| Backup export safety | BLOCKED | |
| Restore and cache reconciliation | BLOCKED | |
| Account isolation | BLOCKED | |
| Validation and photo upload | BLOCKED | |
| Reboot/recovery | BLOCKED | |

## Release decision

Do not mark physical-device validation complete until all applicable cases pass on a real Android phone. Keep failures as open defects with reproduction steps and app logs. Never use the current unsigned/debug artifact as a production update.
