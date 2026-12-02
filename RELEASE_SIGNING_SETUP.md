# OT Diary 2.2.4 — Production Signing Setup

## Important: preserve the existing signing identity

The current CI can build debug and unsigned release-mode APKs, but it cannot create a production-signed APK until the correct private signing material is configured.

If this app has already been distributed, **do not generate a new keystore as a replacement**. A different signing certificate can prevent an update from installing over the existing app. First identify the certificate used for the currently distributed app.

If the app is distributed through Google Play App Signing, distinguish the Play **app-signing certificate** from the **upload certificate**. A locally signed APK is not automatically interchangeable with a Play-delivered APK. Follow the existing distribution process.

## Required GitHub Actions secrets

Open the repository's **Settings → Secrets and variables → Actions** and add these repository secrets:

| Secret name | Value |
|---|---|
| `OT_DIARY_RELEASE_KEYSTORE_BASE64` | Base64 text of the existing production keystore file |
| `OT_DIARY_RELEASE_KEYSTORE_PASSWORD` | Keystore password |
| `OT_DIARY_RELEASE_KEY_ALIAS` | Existing production key alias |
| `OT_DIARY_RELEASE_KEY_PASSWORD` | Password for that key |
| `OT_DIARY_RELEASE_CERT_SHA256` | SHA-256 fingerprint of the expected production signing certificate |

Never commit the keystore, passwords, or base64 keystore text to the repository. Do not paste them into chat, issues, pull requests, or logs.

## Prepare the keystore value locally

Use the original keystore supplied by the app owner. On Linux, create a single-line Base64 value locally:

```bash
base64 -w 0 /path/to/original-production-keystore.jks
```

On macOS:

```bash
base64 < /path/to/original-production-keystore.jks | tr -d '\n'
```

Copy the output directly into the GitHub secret `OT_DIARY_RELEASE_KEYSTORE_BASE64`. Do not save it in the repository.

## Verify the expected certificate

Inspect the existing keystore locally:

```bash
keytool -list -v -keystore /path/to/original-production-keystore.jks -alias YOUR_EXISTING_ALIAS
```

Use the SHA-256 fingerprint from the correct existing production signing identity as `OT_DIARY_RELEASE_CERT_SHA256`. Confirm it against the certificate used for the currently distributed app before enabling production release.

If the original private key is unavailable, stop here. Do not create a replacement key and claim update compatibility. Recover the original signing identity or determine the correct official distribution recovery path first.

## CI verification

The Safe APK workflow:
1. Decodes the keystore into the runner's temporary directory with restricted file permissions.
2. Builds the release APK using the configured private signing environment variables.
3. Runs `apksigner verify --verbose --print-certs`.
4. Compares the actual SHA-256 certificate fingerprint with `OT_DIARY_RELEASE_CERT_SHA256`.
5. Blocks production release if the signing configuration or certificate check is missing or incorrect.

A successful APK build alone is not proof of production signing. The certificate verification step must pass.

## Current status

- Production signing: **BLOCKED**.
- Existing production keystore and matching certificate: not supplied/verified in this work session.
- Debug and unsigned release-mode APKs: test artifacts only.
- Do not install an unsigned/debug build over the existing production app.
