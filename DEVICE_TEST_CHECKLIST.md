# OT Diary 2.2.3 — Real Device Test Checklist

**Status at audit:** NOT TESTED. Do not uninstall the existing app. Do not attempt in-place update until the old signing certificate is matched.

## Before installation
- [ ] Confirm existing app package is `com.otdiary.app`.
- [ ] Back up OT records, Profile, Salary, Allowance, OT Rate and profile photo.
- [ ] Verify production signing certificate SHA-256 matches the currently installed app.
- [ ] Install only a matching signed build; unsigned CI artifact is test-only.

## Install/update and account
- [ ] Fresh install and registration.
- [ ] Existing signed APK update with local data preserved.
- [ ] Login/logout, password reset and registration recovery.
- [ ] Switch accounts; confirm no cross-account data/photo/queue appears.

## OT and local data
- [ ] Save decimal hours (3.5, 5.25, 7.75), edit and delete.
- [ ] Force save failure; confirm previous value and salary summary restore.
- [ ] Rapid edit/double submit; verify latest value is persisted.
- [ ] Change month with a dirty entry and during save.
- [ ] Reset month; verify only selected month is reset.
- [ ] Offline save/edit/delete, force-stop, reboot, reconnect and verify sync.

## Cloud/settings
- [ ] Profile, monthly target and holiday add/delete sync.
- [ ] Device A deletes holiday; stale Device B reconnects; deletion remains.
- [ ] Two devices edit same date/target; record conflict behavior.
- [ ] Permission denied, invalid queue and recovery-required status.

## Photo/backup/restore
- [ ] Photo select/compress/upload/retry and rapid photo changes.
- [ ] Failed upload keeps previous avatar; account switch during upload.
- [ ] Backup status COMPLETE/PARTIAL/FAILED is truthful.
- [ ] Restore preview/conflict handling and repeated restore without duplicates.
- [ ] Restore profile fields/targets/holidays and record partial failures.

## Android features
- [ ] Notification permission, immediate and two-minute test notification.
- [ ] Daily reminder, reboot reschedule, reminder-off cancellation.
- [ ] Home screen widget refresh, month rollover, logout/account switch.
- [ ] PDF and CSV export.

Do not mark any item PASS until performed and recorded on a physical device.
