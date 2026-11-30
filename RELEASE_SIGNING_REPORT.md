# Release Signing & Update Compatibility — 2.2.2

- App ID: `com.otdiary.app`
- Version: `2.2.2+5`; Android versionCode 5.
- Debug APK and Release-mode APK were built and uploaded by Main Run #134 and Stability Run #75.
- Release-mode APK uses debug signing and is labeled debug-signed.

**BLOCKED:** No production keystore or matching old production certificate was available to compare. No `apksigner verify` certificate match was established. Do not claim update compatibility or production readiness.

Do not uninstall the currently installed app. Back up local OT/Profile data before attempting any update; signature mismatch can prevent an in-place install.
