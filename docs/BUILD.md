# Building Daybreak

Use the stable SDK pinned in the [Flutter setup action](../.github/actions/flutter/action.yml). The lockfile is committed. Run commands from the project root.

## Android

Use JDK 21 and Android SDK 37.0. Install Android SDK Platform 37.0 and its build tools. The minimum Android version is 10 (API 29).

```sh
flutter pub get --enforce-lockfile
TZ=America/New_York dart run tool/check_calendar.dart
flutter build apk --debug --no-pub
(cd android && bash gradlew :app:testDebugUnitTest)
flutter run
```

The Flutter build prepares the Gradle wrapper. The debug APK is under `build/app/outputs/flutter-apk/`. Local release builds also use the debug identity unless you supply an ignored `android/key.properties` containing storeFile, storePassword, keyAlias and keyPassword. A relative storeFile is resolved from the Android project root. Never commit a keystore or credentials.

On a physical device, test notification access, exact scheduling on Android 12, lock-screen access on Android 14+, Doze, volume, reboot before unlock, clock changes, and reopening after a force-stop. Try a phone without NFC. The [native JVM tests](../android/app/src/test/) cover scheduling decisions independent of a physical device.

### Direct-download APK

The GitHub release APK has an optional Device Admin switch, off by default. Build it with the following command.

```sh
DAYBREAK_DIRECT_APK=true flutter build apk --release --no-pub
```

Keep the variable scoped to that command. For Google Play, use the ordinary `flutter build appbundle --release --no-pub`. The normal build excludes the receiver and its metadata. [Google Play’s policy](https://support.google.com/googleplay/android-developer/answer/9888380) prohibits using Device Admin to block removal.

Before distributing a direct APK, check the packaged manifest for DaybreakAdmin protected by BIND_DEVICE_ADMIN and an empty uses-policies element. On a test phone, decline the consent sheet and the Android prompt separately, then activate. Verify the Settings switch follows Android and that deactivation works both in the app and through Device admin apps. Confirm removal is possible afterward. Deactivate before switching to a standard build.

For a protected test alarm, check snooze, skip, edit, delete and the task used to remove protection. Verify the follow-up after Active apps → Stop. Verify a separate backup in the other Clock app, including a weekly alarm that crosses midnight. Test recovery after a force-stop where available. Do not assume every vendor provides the same controls.

## iOS

Use macOS with Xcode 26.1 or later, an iOS 26 device and a developer team with NFC access. Install CocoaPods for dependencies that require it. Open [Runner.xcworkspace](../ios/Runner.xcworkspace) after running the following commands.

```sh
flutter pub get --enforce-lockfile
flutter build ios --config-only --no-codesign --release --no-pub
open ios/Runner.xcworkspace
```

Set the team for Runner and Countdown. The project uses the build setting DAYBREAK_TEAM. The app identifier is `com.maxkendall.daybreak` and the widget identifier is `com.maxkendall.daybreak.Countdown`. If using personal IDs, update both and keep the extension under the same prefix. Runner needs NFC tag reading and its own Keychain group. Use Xcode to run the Runner scheme on the device. The unsigned CI archive requires signing before installation.

Test the native Stop and Start challenge controls, the snooze countdown, lock-screen delivery under Focus and Silent, app relaunch, StandBy, camera permission denial and a missing sticker. A weekly backup is registered for the next occurrence only. Validate rearming after each action. Test near the five-minute boundary to check cancellation. Run the [RunnerTests](../ios/RunnerTests/) scheme tests on a compatible simulator or device.

## GitHub Actions

| Workflow | When | Output |
| --- | --- | --- |
| [Tests](../.github/workflows/tests.yml) | Code pushes, pull requests and manual runs | Flutter analysis and tests, Android debug APK, direct ARM64 APK, manifest checks and JVM tests, unsigned iOS build including Countdown |
| [Build](../.github/workflows/ios.yml) | Stable tag push, published stable GitHub Release, or manual run | Build Android APK/AAB and dispatch iOS builds. Automatic runs publish to GitHub Releases, Play internal and TestFlight. |
| [iOS release](../.github/workflows/ios-release.yml) | Manual or dispatched by Build | Unsigned IPA, optionally attached to an existing release |
| [iOS TestFlight](../.github/workflows/ios-testflight.yml) | Dispatched by Build or run manually | Signed IPA. Automatic store releases enable upload. Manual dispatch defaults to upload off. |
| [App Store Connect build status](../.github/workflows/asc-build-status.yml) | Manual | Processing status for an iOS build number |

For an artifact-only run, open **Build** and choose the platforms with **publish** and **stores** off. Use tag `v0.1.0` to build that exact version, or choose a patch, minor or major bump. The build number is 2000 + major × 10000 + minor × 100 + patch. An existing tag always rebuilds its own commit.

### Cut a release

1. Wait for checks to pass on the commit you want to release on `main`. Choose a new stable tag whose build number exceeds the highest version code on Google Play. For example, `v0.1.8` builds version `0.1.8` with build number `2108` on both platforms.
2. Tag that commit and push the tag. Replace `v0.1.8` with your release version.

   ```sh
   git fetch origin main
   git tag -a v0.1.8 origin/main -m 'Daybreak 0.1.8'
   git push origin refs/tags/v0.1.8
   ```

3. Check **Build** for the GitHub Release and completed Play internal release. Check the dispatched **iOS TestFlight** run for the signed upload and App Store Connect for processing status. The workflows publish only to Play internal and upload to TestFlight without submitting for App Store review.

Tags such as `v0.1.8-rc1` and GitHub prereleases do not trigger store publishing. Publishing a stable GitHub Release separately also starts **Build**. Releases created by the workflow token do not trigger another run. If both entry points run, Play skips an already completed internal version and TestFlight skips a build that App Store Connect has already accepted or is processing. Rerun a failed publishing job after fixing the cause. Keep release tags on their original commits.

Manual **Build** runs still default to **publish** and **stores** off. Enable **publish** to create or update the GitHub Release. Enable both to publish the selected platforms to the stores.

### Signing and stores

Use repository Actions secrets. The tests and unsigned workflows need no distribution credentials.

- **Android publishing** requires ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS and ANDROID_KEY_PASSWORD. Play internal additionally requires PLAY_SERVICE_ACCOUNT_JSON and a configured Play listing. Complete the exact alarm, full-screen alert and foreground service declarations applicable to the app.
- **iOS signing** requires `APPLE_TEAM_ID`, `IOS_DISTRIBUTION_P12_BASE64`, and `IOS_DISTRIBUTION_P12_PASSWORD`. Set `IOS_DISTRIBUTION_CERT_ID` to identify the shared certificate directly or let the workflow look it up by serial number. `IOS_PROVISIONING_PROFILE_BASE64` and `IOS_WIDGET_PROFILE_BASE64` independently override profile lookup for the app and widget. Both profiles must include the shared certificate.
- **Profile lookup and TestFlight uploads** require `APP_STORE_CONNECT_API_KEY_BASE64`, `APP_STORE_CONNECT_KEY_ID`, and `APP_STORE_CONNECT_ISSUER_ID`. For each bundle ID that needs a profile, the workflow reuses an active App Store profile with more than seven days left or creates one with the shared certificate. Cleanup removes runner-local signing material. Store credentials in GitHub Actions secrets.

Run the mocked store tests locally with `python3 -m unittest discover -s tool -p '*_test.py'`.

The version and signing helpers follow the Simmer and Fall Line workflow conventions. See the [tool license](../tool/LICENSE). The two bundled alert tones can be regenerated with `python3 tool/alarm_tones.py`.

## Before a public release

Verify the [device matrix](PLAN.md#build-sequence-and-acceptance-checks) on an iPhone, Pixel and Samsung. Record OS version, expected time, actual alert time, action, backup result and next scheduled alarm. Include a cold launch, reboot, overlapping alarms, an interrupted escape, camera denial, offline QR and barcode matching, and both blank and already-written NFC tags.
