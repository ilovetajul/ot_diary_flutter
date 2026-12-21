# ⚡ OT Diary — Flutter App

আধুনিক ওভারটাইম ট্র্যাকার। Flutter, Firebase Authentication এবং Firebase Realtime Database ব্যবহার করে তৈরি।

## মূল ফিচার

- Firebase Authentication (লগইন/রেজিস্ট্রেশন)
- Firebase Realtime Database-এ User-specific OT ও Profile
- Local-first OT entry এবং Internet এলে automatic Firebase sync
- মাসে কতদিন ৩/৫/৭ ঘণ্টা বা অন্য OT duration হয়েছে তার breakdown
- Profile photo (local preview + Firebase Storage upload queue)
- নির্দিষ্ট সময়ে প্রতিদিনের OT reminder
- মাসিক Chart ও PDF report
- বাংলা UI

## Firebase data compatibility

পুরোনো Firebase paths অপরিবর্তিত:

- `users/{uid}/profile`
- `users/{uid}/ot/{yyyy_MM}/{day}`

পুরোনো profile field (`name`, `idNo`, `basic`, `allowance`, `rate`, `email`) রাখা হয়েছে। `photoUrl` নতুন optional field। কোনো automatic data migration বা deletion নেই।

## Firebase setup

`lib/firebase_options.dart`-এ বর্তমান Firebase project configuration রাখা আছে। Android build-এর জন্য এই configuration ব্যবহার হয়; এই Workflow-তে `google-services.json` Secret প্রয়োজন হয় না।

Profile photo cloud upload করতে Firebase Console-এ Storage Enable করুন এবং নিজের user-specific Storage Rules সেট করুন। Rules উদাহরণ `FIREBASE_STORAGE_RULES_EXAMPLE.md`-এ আছে।

Realtime Database Rules অবশ্যই এমন হতে হবে যাতে authenticated user শুধু নিজের `users/{uid}` node access করতে পারে। বিদ্যমান Rules না দেখে সেগুলো Replace করবেন না।

## Build

```bash
flutter pub get
dart run flutter_launcher_icons
flutter analyze
flutter test
flutter build apk --release
```

GitHub Actions `main`, `master`, এবং `fix/**` branch-এ APK build করে Artifact হিসেবে সংরক্ষণ করে। Workflow বিদ্যমান Android project মুছে বা নতুন করে তৈরি করে না; শুধু অনুপস্থিত Gradle wrapper files temporary Flutter template থেকে পূরণ করে এবং launcher icon generate করে।

## AdMob test integration

- Google Mobile Ads is initialized independently so ad availability cannot block app startup.
- The calendar uses Google's official adaptive banner test unit; the interstitial uses Google's official test unit only.
- The banner is placed below the calendar shortcut and remains hidden when loading fails.
- Interstitials are considered only at month navigation after at least 8 successful OT saves; never during typing or saving.
- No production ad unit IDs, personalized advertising, or live monetization are configured in this repository.
- Before any store release, the app owner must complete the applicable privacy, age-rating, consent, and platform-policy review. Production signing must use the original app-signing key; do not generate a replacement key for an existing Play Store app.

## Android compatibility

- Compile SDK: Android 16 (API 36)
- Target SDK: Android 16 (API 36)
- Minimum SDK: Android 5.0 (API 21)
- Google Play-এর 2026 নতুন App ও Update submission requirement অনুযায়ী Target API 36 রাখা হয়েছে।

## Offline data সতর্কতা

OT ও Profile প্রথমে local cache-এ সেভ হয় এবং pending sync queue-তে থাকে। Internet এলে Firebase-এ sync হয়। Offline অবস্থায় নতুন তথ্য যোগ করলে Sync শেষ হওয়ার আগে App Uninstall বা Clear Data করবেন না; এতে unsynced local cache মুছে যেতে পারে।

## Version

`2.2.4+8`


<!-- AdMob test integration dependency resolution is handled by Flutter Pub during CI. -->
