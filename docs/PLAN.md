# Daybreak design and build plan

**Status** · Design specification for the device beta. See the [implementation and platform limits](../README.md) for current behavior. The [interactive studies](mockups.html) use sample data and schedule no alarms. Daybreak is the selected visual direction and working name.

**First release** · Flutter on iOS 26+ and Android. Alarms and quick naps come first. Each challenge alarm has its own sound behavior, configurable emergency escape and optional backup ring. Timers, stopwatch and world clocks follow later.

## Product promise

At bedtime, answer “When will it ring, and what will I have to do?” At wake-up, put that one action within reach. Make a regular alarm quick enough for a ten-minute nap and a challenge alarm deliberate enough to get someone out of bed.

One person can use both. A weekday alarm can require the bathroom tag, a Saturday alarm can stop with a swipe, and an afternoon nap can finish with one tap. No global difficulty setting, compulsory account, network dependency or permission tour.

### Two mornings to design around

- **Everyday.** At 10:54 PM on Sunday, tap +, set 7 AM, select weekdays and save. Ask for scheduling access at that point. After native confirmation, show “Tomorrow, 7:00 AM · in 8h 06m.” On Monday night, change Tuesday to 8 AM only. Immediately show when 7 AM resumes.
- **Heavy sleeper.** Choose “Scan something,” name a bathroom sticker, enroll it and rehearse. The bedtime summary reads “7:00 AM · 1 snooze · Bathroom tag.” In the morning the system alarm leads to the scan. A match ends this occurrence. A missing tag leads to an offline escape. Neither path disables Tuesday's alarm.

## Screens and interactions

| Surface | Essential behavior |
| --- | --- |
| Alarms | Next confirmed alarm, relative time, day, challenge and backup if enabled. Show a useful empty state, quick nap, add, edit, enable, duplicate, delete with undo, and a single-occurrence skip with its resume date. Keep scheduling failures visible beside the affected alarm. |
| Editor | Start at the time picker. Respect device time format, locale and week start. Offer once, a specific date, daily, weekdays, weekends and custom days. Put label, sound preview, vibration where available, snooze duration and limit, and dismissal below. Show exact next occurrence before save. Preserve edits on failure. |
| Challenge library | Saved targets with name, type, test action and linked alarms. Show which alarms are affected before replacing or deleting a target. Require a working alternative or disable affected challenge alarms explicitly. |
| Native alert | Time, meaningful label and the supported system actions. A single action should get the user from the alert to the relevant task, allowing for unlock. Explain the device's actual controls during rehearsal. |
| In-app ringing | One large task, remaining snoozes visibly separate, emergency escape always reachable. Restore this screen after interruption. After success, give haptic feedback and show the next alarm without requiring another tap. |
| Readiness | Show exact scheduling, alert presentation, sound and enrolled target status separately. Surface known problems and a direct fix. Offer a real alarm in 30 seconds plus an optional silent challenge rehearsal. Isolate tests from actual alarms. |
| Quick nap | Start a 10, 20 or 30 minute nap or choose a custom duration. Show the actual wake time and cancel or extend without adding an alarm to the weekly list. Default to ordinary dismissal with an option to reuse a challenge. |

**Interaction rules.** Keep unsupported options out of the editor and explain meaningful limits when transferring settings. Show a bounded quiet countdown only when the platform can honor it. Use system text scaling, a linear screen-reader order, high contrast, reduced motion, one-handed targets of at least 48 logical pixels and feedback beyond color. Keep native emergency calling and device controls available.

### Daybreak visual system

Use a deep navy background, ivory numerals and peach controls. Keep the illustrated mountains and warm horizon behind the next alarm, away from small text. Use DM Sans with tabular figures where available. Let the landscape respond subtly to the time of day. Reduce movement when requested and provide a dim bedside mode. The sun is decorative, so always communicate time in text. Keep scanning surfaces uncluttered.

Use three primary destinations in v1. **Alarms** contains the next ring, schedule list and quick nap. **Challenges** manages targets and rehearsals. **Settings** holds defaults, readiness and accessibility. Show a compact wake-up summary in the editor for a challenge alarm. Ordinary alarms save directly without extra configuration steps.

The [interactive study](mockups.html) opens on the chosen design. Change the sound window, backup, escape type or duration to update the review. The other tabs preserve the alternatives for comparison. The Ringing screen represents the app after the system presents its native alert. Code demo illustrates the original ten-code task at an accelerated pace. Settings and demo progress are temporary.

## Dismissal design

Start with ordinary stop, one challenge, or an optional short sequence. Default to ordinary stop. For sequences, show the complete order before enabling, persist each completed step and never restart the whole sequence on a misread. Allow one of several equivalent targets within a step. Limit the first implementation to two steps until wake-up testing proves longer routines useful.

| Task | Enrollment | At wake-up |
| --- | --- | --- |
| QR | Scan an existing code or generate a random printable card. Name it and verify a second live scan. | Open the rear camera with torch and focus controls. Compare the code locally, never follow URLs or import gallery images. |
| Barcode | Scan a familiar product. Support EAN-8, EAN-13, UPC-A and Code 128 first. Normalize UPC-A and its zero-prefixed EAN-13 equivalent only. | Identify the intended object by its label. Ignore repeated frames. On mismatch say “Looking for toothpaste” and keep scanning. |
| NFC | Start a foreground session. Read a compatible NDEF sticker. Optionally write a random token to a blank writable sticker after explicit consent, then read it back. Never overwrite an existing tag. | Give a short placement hint. Allow unlock, canceled sessions and retries. Detect unsupported or disabled NFC before setup and offer escape if availability changes. |
| No equipment | Choose a short memory sequence, mental math or a paced confirmation exercise. Preview the difficulty. | Use large controls, no ads, no online checks, no fine timing requirement. Offer a screen-reader-compatible variant. |

Store a local keyed fingerprint of the normalized target, its type and a user-chosen label. Exclude raw payloads, camera frames and tag contents from storage, logs and analytics. Exclude target secrets from device backups and require re-enrollment if a restore loses the key. A copy of a matching code may work. This is a wake-up aid, so avoid claims that it verifies location or identity.

### Sound while completing a task

Choose per alarm between continuing to ring, a 30-second quiet window and a 60-second window. Offer 30 seconds initially. Start the window only on an explicit action to begin the challenge. Display remaining quiet time. Preserve the deadline through navigation, backgrounding and a failed scan. When supported, native playback resumes at expiry if still unfinished. Opening the scanner repeatedly never buys more time.

Only offer behaviors that work on the device. In particular, an iPhone system Stop action can end the sound. Never present a guaranteed 30-second restart when iOS cannot deliver it. Show the independent backup time and allow testing before relying on it.

### Configurable emergency escape

Set an app default and allow a per-alarm override. Show the choice before arming and let the person try it. Freeze the chosen task for the current firing so opening settings half-asleep cannot shorten it. Keep accessible controls available.

| Option | Effort at the proposed 30-second default |
| --- | --- |
| Copy codes | Enter ten changing three-digit codes. Reveal one every three seconds. Provide a large number pad and speak each digit separately for screen readers. |
| Timed holds | Complete six five-second holds with a release between them. Preserve completed stages. |
| Mental math | Solve six short sums using an on-screen keypad. Space questions five seconds apart. |
| Paced taps | Confirm ten prompts, each at least three seconds apart, with accessible controls for screen readers and switch input. |

Offer 15, 30 and 60 seconds of minimum effort. Adjust the number of stages accordingly, enforce the minimum with a monotonic clock, and retry only the current step on a mistake. Preserve progress through interruptions. No hardware, account, network or payment is needed. Start with 30 seconds of copy codes unless the user chooses otherwise.

Keep escape visible from every challenge, including after a denied permission or failed scan. Offer a configurable one-time pause with a visible countdown and automatic sound resumption. Silencing and completing are separate events. Completing escape cancels this occurrence and its backup, records “Escaped” locally and leaves future repeats intact. Returning to the original challenge preserves escape progress for this firing. A failed backup cancellation needs a visible warning and retry.

### Three additions worth building early

1. **Tomorrow only.** Skip, shift the time, or use a travel challenge for the next occurrence. Show the date the original routine returns. Never silently drop a repeat to implement an exception.
2. **Rehearse tonight.** Lock the phone for a 30-second test. Verify sound, unlock, scan and escape in the actual bedroom. A pass records what was tested and when. It does not guarantee future delivery.
3. **Optional backup, off by default.** “If I haven’t finished by 7:05, ring once more.” Schedule it ahead of time, display it beside the main alarm, and cancel it on verification or escape. Keep it distinct from an optional later “Still awake?” check after success. Avoid stacking snooze and backup alerts or silently enabling repeat rings.

## Native integration

Use Flutter for shared screens, settings, challenge logic and accessible interactions. Use a typed Flutter platform interface to Swift and Kotlin. Native code owns delivery, persistent registrations, alarm actions and recovery. The initial alarm must work with the Dart engine stopped, the screen locked and the phone offline.

| | iPhone | Android |
| --- | --- | --- |
| Platform baseline | iOS 26+ using AlarmKit. | Start testing at Android 10 and on the latest supported OS. Check hardware and permission capabilities at runtime. |
| Alarm delivery | Ask for AlarmKit authorization on first save. Use relative schedules for local routines and fixed schedules for absolute dates. Authorized alarms can break through Silent and Focus. | Use AlarmManager.setAlarmClock for each occurrence, then schedule the next from native code. A receiver starts an appropriate foreground service for alarm audio and vibration. Use alarm audio attributes, respect the user's system settings and check alarm volume. |
| Lock screen | System alert with Stop and one optional secondary action. Use Snooze for everyday alarms and Start challenge for challenge alarms. Handle App Intents on cold launch. Provide the required WidgetKit Live Activity for countdowns including snooze and quick naps. Test StandBy and paired Watch behavior. | Use a high-importance alarm notification with full-screen intent where allowed. Expect a heads-up notification when unlocked. Route to a lock-screen-capable activity and request normal unlock for sensitive actions. Keep a usable notification if full-screen access is off. |
| Permissions | Show denied authorization and a settings link. Explain that hiding or requiring an app lock can cause alarms to fail. Camera usage text and NFC entitlement apply only to the relevant features. | Check exact scheduling access on Android 12 and 12L. For Android 13+, evaluate USE_EXACT_ALARM under the dedicated alarm-clock policy and request notification access. Check full-screen access on 14+. Declare the appropriate service type and complete Play declarations. |
| Recovery | Reconcile AlarmKit registrations and intent events on launch and resume. Handle schedule limits explicitly. Do not depend on the user opening the app every night. | Handle reboot including Direct Boot, package replacement, time and zone changes and permission recovery. Store only minimal scheduling data before unlock. On return after force-stop, restore and show affected alarms. |
| Sound | Start with system default and validated local sounds. Test which controls are available for each alert type. | Offer system alarm tones, local sounds, vibration patterns and gradual volume where supported. Fall back to a bundled sound if an asset disappears. |

**What strict mode can mean.** iOS provides Stop and supports physical-button dismissal. If Stop is used, keep the occurrence unverified and respect the documented backup setting. Android can require a task before dismissing an alarm. The direct-download Android build also offers voluntary Device Admin activation. Android controls removal and the availability of Force stop. The owner can always deactivate Daybreak. Never label a challenge impossible to bypass. A scanner is foreground work on both platforms. Never assume a locked phone can read a tag, silently launch a camera or open Flutter by itself.

### Scheduling rules to prove before polishing

- **Save.** Write a pending revision, have native code register it, await confirmation, then mark it active. If replacement fails, preserve or restore the prior registration and show its real time. Report partial failures, especially an unscheduled backup. On launch, reconcile pending changes against platform records.
- **Repeat and exceptions.** Prefer native recurring rules on iOS. Prototype single skips and return to a recurrence without reopening the app. If an exception requires a finite list of individual registrations, show the last guaranteed date and keep the original series safe. Defer combinations that cannot be made reliable. On Android, schedule the next eligible local occurrence and compute the following one at delivery.
- **Time.** Store local clock time and weekday rules separately from absolute instants. Test the proposed daylight-saving policy of one ring at the first valid local minute after a gap and one at the first occurrence of a repeated time. Verify the native platform's behavior and surface differences in previews. Relative naps use elapsed time across wall-clock changes.
- **Backup and snooze.** Give each firing its own ID. If a 7:00 alarm has a 7:05 backup, a five-minute snooze should lead to exactly one 7:05 alert. Reuse the registered backup when it serves that purpose. Validate cancellation and replacement on a physical device. Disable conflicting combinations until proven. A successful scan at the backup boundary must also stop a backup already in progress.
- **Concurrent alarms.** Keep distinct records for two alarms at the same minute. Present a queue if both require attention. Escaping one must not mark the other complete. Record actual system stop behavior when the OS silences multiple alerts.
- **Failure.** A missing registration, unavailable sound, revoked permission, exhausted schedule limit and blocked full-screen presentation have different fixes. Use specific language such as “7:00 is scheduled. Tap the notification to open the challenge.” Never report a successful save based only on a local switch.

### Data and testing boundaries

| Record | Ownership and purpose |
| --- | --- |
| Alarm rule | Local durable data for schedule, enabled state, label, sound, snooze, challenge steps, exceptions and revision. |
| Registration | Native platform ID, rule revision, reported next ring when available, role such as primary or backup, and last scheduling result. |
| Occurrence | One firing with snooze count, current step, quiet deadline, escape progress and final outcome. Keep system silence separate from challenge completion. |
| Target | Local key reference, fingerprint, display name, format and last successful test. |
| Native event | Unique action ID and occurrence ID for snooze, stop, open task and completion. Persist before handing off to Flutter. Replaying a callback must be harmless. |

Use local storage with migrations and a native event queue, with shared test fixtures for calendar calculations across Dart, Swift and Kotlin. Prototype [mobile_scanner](https://pub.dev/packages/mobile_scanner) with bundled offline Android detection and [nfc_manager](https://pub.dev/packages/nfc_manager) with [NDEF support](https://pub.dev/packages/nfc_manager_ndef) behind interfaces. Confirm maintenance, device support and licensing before pinning versions. Keep notification content minimal when locked. No cloud account or analytics needed for the first release.

## Build sequence and acceptance checks

| Order | Deliverable | Ready when |
| --- | --- | --- |
| 1 | Real native wake-up on both platforms, using a minimal Flutter scheduling screen | On a physical iPhone, Pixel and Samsung, schedule a test, close the UI, lock the phone, ring, snooze once, stop and verify the next repeat. Exercise cold challenge launch, system Stop, optional backup and recurring exceptions early. Document unsupported combinations. |
| 2 | Everyday alarm experience in the chosen visual style | A new user can set a simple alarm in one editor, confirm the next date, edit or undo a skip, test sound and fix a denied permission. A failed save never looks armed. |
| 3 | Challenge library and escape | Pair and rehearse QR, barcode and NFC. Complete each offline from a real ringing alarm. Handle mismatch, no hardware, interruption and missing targets. Escape from every state with VoiceOver and TalkBack. Verify backup cancellation and no duplicate completion. |
| 4 | Naps and exceptions | Start, extend and cancel a nap without affecting the weekly list. Verify a nap with the app closed. Test per-alarm quiet windows, all four escape methods and all three durations. Verify supported one-off changes revert without another app launch. |
| 5 | Device beta and store preparation | Pass the reliability matrix, overnight trials and accessible UI review. Record device, OS, scheduled and actual alert times, outcome and recovery. Investigate every missed, duplicate or uncancelled alarm before release. Complete entitlements, privacy disclosures and store declarations. |

**Regression matrix**

- Automate next-occurrence calculations around midnight, leap days, time-zone changes, DST gaps and overlaps, skips and one-off overrides. Cover simultaneous alarms, snooze exhaustion, stale events, backup races, duplicate scans, app restarts, storage migrations and failed schedule replacements.
- Run Flutter widget and visual tests at compact and large phone sizes, large text, 12/24-hour time, RTL, dark and light themes, screen readers and reduced motion. Check one-handed completion in a dim room.
- On devices, test airplane mode, low power, Doze, Silent, Focus, DND, Bluetooth routing, zero alarm volume, locked versus unlocked, process death, reboot before first unlock, force-stop and recovery, app updates, hidden or locked iOS app, camera denial, disabled NFC and a lost sticker.
- Include a no-NFC Android phone and a paired Watch when available. Keep Android emulators for routine checks. iOS signing and hardware verification require a Mac with Xcode and a physical iPhone.

## After the first release

Add multiple named timers with pause, resume, repeat and recent presets. Add a stopwatch with laps, split differences and sharing, then searchable world clocks with day offsets and a shared time slider. Verify lap timing after backgrounding and time differences across daylight-saving transitions. Keep quick naps reachable in one tap when adding navigation.

### Further ideas

- A bedside widget showing next alarm, skip once and quick nap, with confirmation for destructive actions.
- Shift rotations, alarm groups and vacation dates, with a calendar preview of actual upcoming rings.
- A printable sheet of named QR cards for different rooms, plus temporary travel targets that expire on return.
- An optional check five minutes after successful dismissal for people who get back into bed. Explain the second ring before arming.
- Private, deletable history showing snoozes, time to get up and which routines help. Skip scores and guilt prompts.

## Platform references

- [Apple's AlarmKit walkthrough](https://developer.apple.com/videos/play/wwdc2025/230/) describes authorization, schedules, sounds, custom intents and countdown Live Activities. The [alert API](https://developer.apple.com/documentation/alarmkit/alarmpresentation/alert-swift.struct) and [AlarmKit FAQ](https://developer.apple.com/forums/thread/797158) explain system controls, limits and delivery caveats.
- Android's [alarm scheduling guide](https://developer.android.com/develop/background-work/services/alarms/schedule), [time-sensitive notifications](https://developer.android.com/develop/ui/compose/notifications/create-notification#urgent-message) and [Android 14 changes](https://developer.android.com/about/versions/14/behavior-changes-14#secure-fsi) describe exact scheduling and full-screen access. Check [Google Play declarations](https://support.google.com/googleplay/android-developer/answer/13392821?hl=en) before distribution.
- [Direct Boot](https://developer.android.com/privacy-and-security/direct-boot) and [Android 15 stopped-state behavior](https://developer.android.com/about/versions/15/behavior-changes-all) guide recovery. [Core NFC background reading](https://developer.apple.com/documentation/corenfc/adding-support-for-background-tag-reading) and [Android tag IDs](https://developer.android.com/reference/android/nfc/Tag#getId()) explain why foreground NDEF enrollment is preferred.
