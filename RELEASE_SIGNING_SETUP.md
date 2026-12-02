# OT Diary 2.2.4 — Android Release Signing Setup

## Signing identity decision

A **new release signing identity** has been generated for fresh installation after the previous app is uninstalled.

- Key alias: `otdiary-release`
- Keystore type: PKCS12
- Certificate SHA-256: `FA:10:D7:B7:2A:29:6F:0D:9F:CA:9C:DC:9B:19:AE:C9:9A:11:37:E0:70:C2:B8:F2:BF:41:36:D2:0A:AA:06:CE`
- Private key file: `otdiary-release-2026.p12` (provided separately to the repository owner)

This is a **replacement signing identity**, not the old production certificate. It will install as a fresh app after uninstalling the old app, but it cannot update any copy still installed with a different signing certificate. If other users have the old app, they must either keep using the old signing identity or uninstall/reinstall after preserving their data. Do not distribute this replacement-signed build as an in-place update to existing installs.

## Required GitHub Actions secrets

Open the repository's **Settings → Secrets and variables → Actions** and add all five repository secrets using the private values file provided separately:

| Secret name | Value |
|---|---|
| `OT_DIARY_RELEASE_KEYSTORE_BASE64` | Base64 text of the provided new keystore |
| `OT_DIARY_RELEASE_KEYSTORE_PASSWORD` | Keystore password |
| `OT_DIARY_RELEASE_KEY_ALIAS` | `otdiary-release` |
| `OT_DIARY_RELEASE_KEY_PASSWORD` | Key password |
| `OT_DIARY_RELEASE_CERT_SHA256` | Certificate SHA-256 shown above |

Never commit the keystore, passwords, or Base64 keystore text to the repository. Do not paste them into chat, issues, pull requests, or workflow logs. The private values file contains sensitive signing material: keep it offline/private and securely delete temporary copies after the GitHub secrets are configured. Keep at least two private backups of the keystore and its password.

## CI verification

The Safe APK workflow:
1. Decodes the keystore into the runner's temporary directory with restricted file permissions.
2. Builds separate APKs for `arm64-v8a`, `armeabi-v7a`, and `x86_64`.
3. Runs `apksigner verify --verbose --print-certs` on every split APK.
4. Compares each certificate SHA-256 fingerprint with `OT_DIARY_RELEASE_CERT_SHA256`.
5. Runs an Android 11 (API 30) emulator installation and launch check. Once signing secrets are configured, it installs the signed `x86_64` release APK; before that, it tests the signed debug APK only.
6. Blocks a non-PR production build if signing or certificate verification is missing or incorrect.

## APK selection

- Most modern Android phones: `app-arm64-v8a-release.apk`
- Older 32-bit ARM phones: `app-armeabi-v7a-release.apk`
- Android x86_64 emulator/device: `app-x86_64-release.apk`

Do not install more than one ABI split. Choose the APK matching the phone's CPU architecture. If uncertain, check the device's supported ABIs first.

## Current status

- New signing identity: generated and backed up separately.
- GitHub Actions signing secrets: **awaiting repository-owner configuration**.
- ABI-specific APK build and Android 11 emulator install test: workflow updated; fresh CI run pending.
- Production release: **BLOCKED until all five secrets are configured and certificate verification passes**.
