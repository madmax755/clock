<p align="center">
  <img src="assets/icon.svg" width="76" alt="">
</p>
<h1 align="center">Daybreak</h1>
<p align="center">
  A Flutter alarm clock for iPhone and Android.<br>
  Sleep in on Saturday. Scan the bathroom tag on Monday.
</p>

<p align="center">
  <a href="https://github.com/madmax755/clock/actions/workflows/tests.yml"><img src="https://github.com/madmax755/clock/actions/workflows/tests.yml/badge.svg?branch=main" alt="Mobile CI"></a>
</p>

<p align="center">
  <a href="#try-it"><strong>Try it</strong></a> ·
  <a href="docs/PLAN.md"><strong>Product plan</strong></a> ·
  <a href="docs/BUILD.md"><strong>Build and release</strong></a>
</p>

<p align="center">
  <img src="docs/screens/alarms.png" width="31%" alt="Daybreak showing the next alarm above a mountain sunrise">
  &nbsp;
  <img src="docs/screens/challenge.png" width="31%" alt="A mental math challenge with a 30-second quiet period">
  &nbsp;
  <img src="docs/screens/ringing.png" width="31%" alt="An active alarm with Start task, Snooze and Emergency escape">
</p>

**Device beta** · These are Flutter screens with sample alarms. Locked-phone delivery, camera and NFC still need real-device testing. Keep a second alarm for important mornings while testing.

## Try it

1. Open the latest successful [Tests workflow](https://github.com/madmax755/clock/actions/workflows/tests.yml) on GitHub and download **daybreak-direct-arm64-debug-signed** for an ARM64 Android phone with the optional Device Admin switch. The **daybreak-debug** artifact works on more architectures and omits that switch. Unzip it to get the APK. For iPhone, [build with Xcode](docs/BUILD.md).
2. Tap **+** and tap the large time to change it. Select repeat days or choose a date. Save the alarm and allow native scheduling when prompted.
3. Choose **Wake-up challenge** to pair a QR code, barcode or NFC sticker. You can also try math, memory or paced taps without any hardware. Set up two steps or allow several targets to complete one step.
4. Use **Silent rehearsal** to practice. Use **Test** in the editor to schedule a separate alarm in 30 seconds, then lock your phone. Cancel an upcoming test from the alarm list.

## Make it yours

**Everyday alarms.** Set snooze length and limits, preview sounds, duplicate a routine or start a quick nap. Naps can be extended. On Android, pick a device tone, vibration pattern and gradual volume. Use the alarm menu to skip or move only the next repeat on Android. Both platforms support swapping the next challenge for math while traveling.

**A quiet walk.** Keep ringing or take 30 or 60 quiet seconds while getting to a target. An optional backup rings once at the five-minute mark if unfinished. Snoozing never pushes that deadline back.

**Lost the sticker?** [Emergency escape](docs/screens/escape.png) offers code entry, timed holds, mental math or paced taps. Choose 15, 30 or 60 seconds of minimum effort. Mistakes only repeat the current step. Immediate silence remains separate from completion.

**Local matching.** Daybreak uses a keyed fingerprint to match scans. It does not store the raw scans or camera images, or open scanned links. Pairing a new blank sticker requires explicit consent. No account is required.

## Wake-up protection

- **Protect alarm** requires the saved task before editing, postponing, skipping, disabling or deleting an enabled alarm or nap. Pick a wake-up challenge or use the timed task for dismissal too. You can always silence the sound in an emergency.
- **Use strong protection** turns on protection, removes snoozes and quiet time, sets the escape task to 60 seconds and adds one follow-up after five minutes if unfinished. Save the alarm to apply it. Change individual settings before saving if needed.
- **Uninstall protection** is optional in the direct-download Android release APK. In **Settings → Wake-up protection**, review the explanation and approve Android’s Device Admin prompt. [Android requires deactivation before removal](https://developer.android.com/work/device-admin). This applies to the whole app even between alarms. On supported phones, Android also disables Force stop. Tap **Check Force stop** to see whether the button is grayed out in App info. Turn off the switch or deactivate Daybreak in Android’s **Device admin apps** at any time. No task is required. Daybreak requests no device security policies. The standard build and Play bundle omit the receiver. On iPhone, Settings includes a guide to Apple’s device-wide Screen Time deletion restriction.
- **Separate Clock backup** opens a compatible Android clock app with a proposed time and optional repeat days. Confirm the alarm there. The label is always “Daybreak backup”. On iPhone, enter the suggested time in Clock yourself. This independent alarm can still ring after Daybreak is stopped or uninstalled. It also rings after a successful challenge, so manage it separately. A weekly copy ignores one-time changes.

Android’s [Active apps stop control](https://developer.android.com/develop/background-work/services/fgs/handle-user-stopping) leaves future scheduled alarms intact. A [force-stop](https://developer.android.com/about/versions/15/behavior-changes-all) can cancel them. Availability of these controls varies by phone. Open Daybreak again to restore future alarms. Android 15+ can also report a force-stop on launch. Test on your phone before relying on these features.

## How delivery works

- **iOS 26+** uses AlarmKit, App Intents and a Countdown Live Activity. [iOS provides a Stop control](https://developer.apple.com/documentation/alarmkit/alarmpresentation/alert-swift.struct). The in-app quiet timer controls foreground playback only. The primary weekly rule runs independently. Daybreak schedules one backup occurrence at a time and re-arms it on completion, system action or reopening the app.
- **Android 10+** uses AlarmManager, a native ringing service and a lock-screen activity. Check **Settings → Alarm readiness** for exact alarm access, notifications, full-screen presentation and volume. Reopen the app after a force-stop.

## Development

Use Flutter 3.50.4 and Dart 3.14.4. The [build guide](docs/BUILD.md) covers prerequisites, native verification, GitHub Actions and optional signing.

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter run
```

[Report a problem](https://github.com/madmax755/clock/issues/new) with device model, OS, alarm type, expected time and what happened. Leave personal QR codes and tag contents out of reports.

The [original design studies](docs/mockups.html) are interactive HTML with sample data. DM Sans and Space Grotesk are distributed under the SIL Open Font License 1.1. See the [app font license](assets/fonts/OFL.txt) and embedded notices in the studies.
