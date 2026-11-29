# FinTrack

A private expense tracker for Android. Everything stays on your phone: no account,
no internet permission, no cloud.

- Reads bank / UPI **SMS** (live, plus import of old messages)
- Reads **payment notifications** (GPay, PhonePe, Paytm, bank apps, ...)
- Detects **bills** from reminder messages and tracks due dates
- **Cash expenses** and income, added by hand
- Auto-categorisation (and it learns when you correct a category)
- Monthly **budgets** per category
- **Subscriptions** with recurring-payment detection
- Search, filters, CSV export

## Get the APK (no installs on your PC)

1. Create a free account at github.com and make a **new private repository** (e.g. `fintrack`).
2. Unzip `fintrack-source.zip` and upload everything inside it to the repository
   (Add file -> Upload files -> drag the contents in, including the `.github` folder).
   If the `.github` folder does not upload, choose Add file -> Create new file, type
   `.github/workflows/build.yml` as the name and paste in the contents of that file.
3. Open the **Actions** tab. The workflow "Build FinTrack APK" starts by itself
   (or press Run workflow). It takes about 5-8 minutes.
4. When it finishes, open the run and download **FinTrack-apk** from Artifacts.
   Unzip it to get `app-release.apk`.
5. Copy the APK to your phone and install it (allow "install unknown apps" when asked).

## First run on Android 15

Android blocks SMS and notification access for apps installed from an APK file.
After installing:

1. Settings -> Apps -> FinTrack -> tap the three-dot menu (top right) -> **Allow restricted settings**.
   (The menu only appears after you have tried to grant a permission once.)
2. Open FinTrack -> Settings -> **Allow & import** to grant SMS access and import old messages.
3. Settings -> **Grant notification access** -> switch FinTrack on.

## Build locally instead

Install Flutter and Android Studio, then:

```
flutter create --org com.fintrack.tracker --project-name fintrack --platforms=android build_app
cp -r lib pubspec.yaml build_app/            # replace the generated ones
cp android_overlay/AndroidManifest.xml build_app/android/app/src/main/
cp -r android_overlay/kotlin build_app/android/app/src/main/
cp -r android_overlay/res/* build_app/android/app/src/main/res/
cd build_app && flutter build apk --release
```


## Notes on signing

Release builds are signed with `signing/fintrack.jks` so every new version installs over the
previous one and keeps your data. Keep this repository **private**: anyone with the key could
sign an app that Android would accept as an update to FinTrack.
