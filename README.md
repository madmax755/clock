<p align="center">
  <img src="assets/icon.svg" width="76" alt="">
</p>

<h1 align="center">Daybreak</h1>

<p align="center">
  A Flutter alarm clock for iPhone and Android.<br>
  Sleep in on Saturday. Scan the bathroom tag on Monday.
</p>

<p align="center">
  <a href="docs/PLAN.md"><strong>Product plan</strong></a> ·
  <a href="https://github.com/madmax755/clock/raw/refs/heads/main/docs/mockups.html"><strong>Download interactive mockups</strong></a> ·
  <a href="#roadmap"><strong>Roadmap</strong></a>
</p>

<p align="center">
  <img src="assets/alarms.png" width="31%" alt="Alarm list with a 7 AM weekday alarm and quick nap">
  &nbsp;
  <img src="assets/challenge.png" width="31%" alt="Bathroom NFC challenge with a 30-second quiet window and an optional backup">
  &nbsp;
  <img src="assets/ringing.png" width="31%" alt="Morning challenge with Scan tag, one snooze and emergency escape">
</p>

**Design stage.** This repository contains the product plan and interactive mockups. There is no installable app yet. The mockups use sample data and cannot ring, read tags or access a camera.

## Try a morning

Download [the self-contained HTML file](docs/mockups.html) and open it in a browser. No build or server is required.

1. In **Daybreak**, change the quiet window and turn the backup off. Watch the wake-up summary change.
2. Choose a different escape task and duration. On a phone, swipe across the panels. Select a panel title to enlarge it.
3. Open **Ringing** and choose **Emergency escape** to try an accelerated copy-code example. The demo starts partway through and skips the real waiting periods.

## What’s planned

- **Everyday alarms** with custom repeat days, labels, sound previews, snooze limits, quick naps and one-off changes that leave the rest of the week alone.
- **Physical challenges** using a printed QR code, a product barcode or an NFC sticker. Pair a target, name it and rehearse before bed.
- **Per-alarm controls** for continued ringing or a short quiet walk to a target where supported. An optional second alarm rings once if the challenge remains unfinished.
- **Emergency escape** that works offline, even when the phone cannot scan. Choose changing codes, timed holds, arithmetic or paced taps, with 15, 30 or 60 seconds of minimum effort.
- **Local data** with no required account. Keep matching fingerprints on the phone and discard raw scans.

## Native alarms

Flutter handles the interface and challenges. The operating system schedules the wake-up so it can ring with the app closed.

On iOS 26+, [AlarmKit](https://developer.apple.com/videos/play/wwdc2025/230/) provides native alerts through Silent and Focus. [Apple keeps a system Stop control](https://developer.apple.com/documentation/alarmkit/alarmpresentation/alert-swift.struct). Stopping the alert and completing a challenge are different actions. The optional backup makes that distinction visible before bed.

On Android, the plan uses [alarm-clock scheduling](https://developer.android.com/develop/background-work/services/alarms/schedule), a native ringing service and a lock-screen alert where allowed. Daybreak should tell you when a permission or setting limits what will happen.

## Roadmap

| Stage | Milestone |
| --- | --- |
| Design | Pick the visual direction, map edge cases and rehearse the main interactions in mockups. |
| First device build | Verify scheduled ringing, snooze, cancellation and recovery on locked iPhones and Android phones. |
| Alarm beta | Add the editor, quick naps, offline scanning, configurable escape and backup cancellation. |
| Release checks | Run overnight tests, check accessibility and verify time changes, restarts and lost permissions. |
| Later | Add timers, stopwatch, world clocks, widgets and shift schedules. |

See the [implementation plan and acceptance checks](docs/PLAN.md#build-sequence-and-acceptance-checks) for details.

## Feedback

[Open an issue](https://github.com/madmax755/clock/issues/new) with the morning routine you want to support, the device and OS, and what you expect to happen. Keep actual tag contents and personal QR codes private.

The design studies embed DM Sans and Space Grotesk under the SIL Open Font License 1.1. Copyright and license notices are included in the HTML.
