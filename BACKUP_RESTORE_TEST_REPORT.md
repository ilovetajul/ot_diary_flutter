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
