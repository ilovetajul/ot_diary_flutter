# OT Diary — Play Store Release Checklist

> Project: OT Diary Flutter  
> Application ID: `com.otdiary.app`  
> Current app version: `2.2.4+8`  
> Tracking branch: `release/ot-diary-2.2.4-mainline-cleanup`  
> Pull request: [#7 — Clean mainline release candidate](https://github.com/ilovetajul/ot_diary_flutter/pull/7)

This checklist is the handover note for completing the Play Store release later. Update the status and date whenever a task is completed.

## 1. Current position (21 Dec 2026)

- [x] Safe APK Build and Production Readiness CI passed on head `74bddcc17330bef7673e8d2bb09dd668e7d3131f`.
- [x] ARM64 Release-mode test-signed APK artifact produced.
- [x] User reported a physical-device test of an earlier Release APK was successful.
- [ ] Complete the remaining manual regression checks listed below.
- [ ] Create a permanent upload keystore.
- [ ] Build and verify a production-signed Android App Bundle (AAB).
- [ ] Complete Play Console listing, declarations, testing and release steps.

**Important:** The current CI test-signed APK uses a temporary key. It is not the permanent Play upload key and must not be used for Play Store publishing or future app updates.

Latest CI:
- Safe APK Build: https://github.com/ilovetajul/ot_diary_flutter/actions/runs/50751369248
- Production Readiness CI: https://github.com/ilovetajul/ot_diary_flutter/actions/runs/50751376231
- Safe APK Build (PR): https://github.com/ilovetajul/ot_diary_flutter/actions/runs/50751376145

ARM64 test APK artifact:
https://github.com/ilovetajul/ot_diary_flutter/actions/runs/50751369248/artifacts/17416988262

## 2. Branch and merge policy

- [ ] Keep PR #7 in Draft until the remaining checks and final review are complete.
- [ ] Do not merge PR #7 into `main` without the repository owner's explicit approval.
- [ ] Keep `main` unchanged while this release candidate is being checked.
- [ ] Before merging later, confirm the PR head, all required CI checks, complete diff, app identity, Firebase paths and backward compatibility.
- [ ] Do not deploy Firebase production rules or modify production data as part of this checklist without a separate explicit approval.

## 3. Manual regression tests before merge

Run these on a test device/account where possible. Record date, app version, result and any issue.

- [ ] Existing user login and logout.
- [ ] Confirm existing OT records and historical dates remain visible and unchanged.
- [ ] Account switching / UID isolation: confirm one user's records never appear in another user's account.
- [ ] Backup export, then restore; verify restored records.
- [ ] Interrupted restore recovery; confirm the app recovers safely after an interrupted restore.
- [ ] Registration recovery: create a test account, sign out, then sign in again.
- [ ] Profile photo upload and display.
- [ ] Profile photo missing-file recovery.
- [ ] Two-device data sync and concurrent update behavior.
- [ ] Pending/offline queue and retry behavior.
- [ ] Holiday-date path and existing-data compatibility.
- [ ] App cold start, force-stop/relaunch and normal navigation; check for black screen or startup failure.

Do not use a real user's account for destructive restore or isolation tests. Keep a verified backup before restore testing.

## 4. Permanent upload keystore (do later, before production AAB)

- [ ] Arrange help from a trusted adult and use a secure computer.
- [ ] Generate one permanent upload keystore locally.
- [ ] Store at least two secure backups of the keystore in separate safe locations.
- [ ] Record the keystore filename, alias and passwords in a secure password manager/offline secure record. Never put secrets in source code, issues, chat messages or commits.
- [ ] Never regenerate or replace the upload key casually. Losing it can complicate future updates.
- [ ] Calculate and record the certificate SHA-256 fingerprint.
- [ ] Add the required GitHub Actions repository secrets (never share their values in chat):
  - `OT_DIARY_RELEASE_KEYSTORE_BASE64`
  - `OT_DIARY_RELEASE_KEYSTORE_PASSWORD`
  - `OT_DIARY_RELEASE_KEY_ALIAS`
  - `OT_DIARY_RELEASE_KEY_PASSWORD`
  - `OT_DIARY_RELEASE_CERT_SHA256`
- [ ] Run the signing workflow and confirm the certificate fingerprint matches the locally recorded fingerprint.

## 5. Production AAB verification

- [ ] Build the AAB only after permanent signing verification succeeds.
- [ ] Confirm the AAB signature and certificate fingerprint.
- [ ] Confirm package/application ID is exactly `com.otdiary.app`.
- [ ] Confirm version code is greater than every version previously uploaded to Play Console.
- [ ] Install and test the corresponding release build on a physical Android device.
- [ ] Keep the signed AAB and release notes in a secure project archive. Never publish the keystore itself as an artifact.

## 6. Play Store preparation

Complete these close to the actual release date; Play Console requirements can change.

- [ ] Confirm the Play Console account and app ownership with the responsible adult/account owner.
- [ ] Prepare app name, short description, full description and support contact.
- [ ] Prepare current screenshots, app icon and feature graphic to Play Console specifications.
- [ ] Complete privacy policy and Data safety disclosures accurately, based on the app's actual Firebase, storage, authentication and advertising behavior.
- [ ] Complete content rating, target audience, ads declaration and app access instructions as applicable.
- [ ] Review current Google Play target API, testing and publishing requirements.
- [ ] Complete the required internal/closed testing and any account-specific testing requirement shown by Play Console.
- [ ] Review AdMob live-ad configuration and consent/privacy requirements with the responsible adult. Keep test ad IDs during development; do not use live ads for test activity.
- [ ] Verify backup/restore, account isolation, login recovery and all critical flows in the final signed build.
- [ ] Submit for review only after all checks are complete and explicitly approved.

## 7. Release-day sign-off

- [ ] Final source commit and PR reviewed.
- [ ] Required CI checks green on the exact release commit.
- [ ] Manual regression results recorded.
- [ ] Permanent upload-key backup verified.
- [ ] Signed AAB fingerprint verified.
- [ ] Play Console declarations and listing reviewed.
- [ ] Release approved by the responsible account owner.
- [ ] After publishing, verify installation/update and crash reports; keep the previous release and recovery notes.

## 8. Notes and test log

Add entries newest first:

| Date | App version / commit | Test or action | Result | Notes |
|---|---|---|---|---|
| 2026-12-21 | 2.2.4+8 / `74bddcc` | CI and ARM64 artifact | PASS | Permanent signing and AAB not configured |

