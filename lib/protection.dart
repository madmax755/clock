import 'package:material_ui/material_ui.dart';

import 'alarm.dart';
import 'challenges/challenges.dart';
import 'clock.dart';
import 'design.dart';

/// Explain why a snoozed alarm can't be changed, before any editor or task opens.
Future<bool> snoozeBlocks(BuildContext context, Clock clock, String id) async {
  if (!clock.snoozed(id)) return false;
  await clock.refresh();
  if (!clock.snoozed(id)) return false;
  if (context.mounted) message(context, snoozedText);
  return true;
}

/// Approve exactly one mutation of the saved revision. Never hold the clock's
/// platform queue while the user works through the task.
Future<bool> saveAlarm(
  BuildContext context,
  Clock clock,
  Alarm draft, {
  bool delete = false,
}) async {
  if (await snoozeBlocks(context, clock, draft.id) || !context.mounted) {
    return false;
  }
  final original = clock.byId(draft.id);
  final change = draft.copy();
  String? approved;
  if (original != null && original.guarded) {
    final attemptId = uuid.v4();
    final verb = delete
        ? 'Delete'
        : !change.enabled
        ? 'Turn off'
        : 'Change';
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (c) => Scaffold(
          appBar: AppBar(title: const Text('Protected alarm')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        '$verb ${original.name}?',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: Theme.of(c).textTheme.titleLarge,
                      ),
                    ),
                    const Hint('Complete the task to confirm this change.'),
                    Expanded(
                      child: EscapeTask(
                        method: original.escape,
                        seconds: original.escapeSeconds,
                        occurrence: attemptId,
                        onComplete: () {
                          if (ModalRoute.of(c)?.isCurrent == true) {
                            Navigator.pop(c, true);
                          }
                        },
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Keep alarm unchanged'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!context.mounted || done != true) return false;
    approved = original.revision;
  }
  return attempt(
    context,
    () => clock.save(change, delete: delete, approvedRevision: approved),
  );
}

class ProtectionSwitch extends StatelessWidget {
  const ProtectionSwitch(this.rule, this.changed, {super.key});
  final Alarm rule;
  final VoidCallback changed;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: const Icon(Icons.shield_outlined),
    title: const Text('Protect alarm'),
    subtitle: Text(
      rule.protected
          ? '${escapes[rule.escape]} · ${escapeDurationLabel(rule.escapeSeconds)} to change or cancel${rule.challenge ? '. Your wake-up challenge stays the same.' : ' and to dismiss.'}'
          : 'Require a task to change, cancel or dismiss',
    ),
    value: rule.protected,
    onChanged: (v) {
      rule.protected = v;
      if (!rule.needsTask) rule.backup = false;
      changed();
    },
  );
}

class _AdminSetup extends StatefulWidget {
  const _AdminSetup(this.clock);
  final Clock clock;

  @override
  State<_AdminSetup> createState() => _AdminSetupState();
}

class _AdminSetupState extends State<_AdminSetup> {
  bool waiting = false;
  String? feedback;

  @override
  void initState() {
    super.initState();
    widget.clock.addListener(checkActivation);
  }

  @override
  void dispose() {
    widget.clock.removeListener(checkActivation);
    super.dispose();
  }

  void checkActivation() {
    if (widget.clock.status.admin == 'on' &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  Future<void> requestActivation() async {
    if (waiting) return;
    setState(() => waiting = true);
    try {
      await channel.invokeMethod<void>('setAdmin', {'enabled': true});
      if (!mounted) return;
      await widget.clock.refresh();
      if (widget.clock.status.admin != 'on') {
        feedback = 'Device Admin is still off.';
      }
    } on Exception {
      feedback = 'Android couldn’t open the activation screen.';
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (feedback == null) ...[
        const Text(
          'Android will ask to activate Daybreak as a device administrator. You’ll need to deactivate it before uninstalling. On supported phones, Android also disables Force stop. This applies even between alarms.',
        ),
        const Caption('You stay in control'),
        const Text(
          'Turn this switch off anytime, or search Android Settings for “Device admin apps” and deactivate Daybreak. No challenge is required.',
        ),
        const Hint(
          'Daybreak requests no wipe, screen lock or password policies. Device Admin cannot guarantee alarm delivery after a force stop.',
        ),
      ] else ...[
        Text(feedback!, style: Theme.of(context).textTheme.titleMedium),
        const Hint(
          'If no prompt appeared, search Android Settings for “Device admin apps”. Select Daybreak and review the activation request. If Android restricts access, you can leave protection off.',
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.open_in_new),
          label: const Text('Open security settings'),
          onPressed: () => attempt(
            context,
            () => channel.invokeMethod<void>('settings', {'kind': 'security'}),
          ),
        ),
      ],
      const SizedBox(height: 14),
      FilledButton.tonal(
        onPressed: waiting ? null : requestActivation,
        child: Text(
          waiting
              ? 'Waiting for Android…'
              : feedback == null
              ? 'Continue to Android'
              : 'Try again',
        ),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Keep off'),
      ),
    ],
  );
}

class AdminSetting extends StatefulWidget {
  const AdminSetting(this.clock, {super.key});
  final Clock clock;

  @override
  State<AdminSetting> createState() => _AdminSettingState();
}

class _AdminSettingState extends State<AdminSetting> {
  bool busy = false;

  Future<void> change(bool enable) async {
    if (busy) return;
    final clock = widget.clock;
    setState(() => busy = true);
    try {
      if (enable) {
        await panel<void>(
          context,
          'Activate Device Admin?',
          _AdminSetup(clock),
        );
        return;
      }
      await attempt(context, () async {
        await channel.invokeMethod<void>('setAdmin', {'enabled': false});
        await clock.refresh();
        // Android completes removal asynchronously.
        for (
          var retry = 0;
          mounted && clock.status.admin == 'on' && retry < 6;
          retry++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          if (mounted) await clock.refresh();
        }
        if (mounted && clock.status.admin == 'on') {
          message(
            context,
            'Still active. Check Device admin apps in Android Settings.',
          );
        }
      });
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.clock.status.admin;
    if (state == 'unavailable') {
      return const ListTile(
        leading: Icon(Icons.admin_panel_settings_outlined),
        title: Text('Uninstall protection'),
        subtitle: Text('Device Admin is unavailable on this phone.'),
      );
    }
    return SwitchListTile(
      secondary: const Icon(Icons.admin_panel_settings_outlined),
      title: const Text('Uninstall protection'),
      subtitle: Text(
        state == 'on'
            ? 'Device Admin active. Turn off here or in Android’s Device admin apps before uninstalling.'
            : 'Require deactivation to uninstall. Android may also disable Force stop.',
      ),
      value: state == 'on',
      onChanged: busy ? null : change,
    );
  }
}

class StrongProtection extends StatelessWidget {
  const StrongProtection(this.rule, this.changed, {super.key});
  final Alarm rule;
  final VoidCallback changed;

  @override
  Widget build(BuildContext context) {
    final applied =
        rule.protected &&
        rule.backup &&
        rule.snoozeLimit == 0 &&
        rule.escapeSeconds == 60 &&
        rule.quietSeconds == 0;
    return ListTile(
      leading: const Icon(Icons.verified_user_outlined),
      title: Text(
        applied ? 'Strong protection selected' : 'Use strong protection',
      ),
      subtitle: const Text(
        'Protect changes, skip snooze and quiet time, require a 60 sec escape and ring again after 5 min if unfinished.',
      ),
      trailing: applied ? const Icon(Icons.check_circle) : null,
      onTap: applied
          ? null
          : () {
              rule
                ..protected = true
                ..backup = true
                ..snoozeLimit = 0
                ..escapeSeconds = 60
                ..quietSeconds = 0;
              changed();
            },
    );
  }
}

class FollowUpSwitch extends StatelessWidget {
  const FollowUpSwitch(this.rule, this.changed, {super.key});
  final Alarm rule;
  final VoidCallback changed;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: const Icon(Icons.alarm_add),
    title: const Text('Ring again after 5 minutes'),
    subtitle: const Text('Once, only if unfinished. Snoozing won’t delay it.'),
    value: rule.backup,
    onChanged: (v) {
      rule.backup = v;
      changed();
    },
  );
}

class ProtectionSettings extends StatelessWidget {
  const ProtectionSettings(this.clock, {super.key});
  final Clock clock;
  @override
  Widget build(BuildContext context) {
    String label(Alarm a) {
      final time = clock.status.next[a.id] ?? a.next(DateTime.now());
      return [
        a.name,
        if (time != null) clockText(context, time),
        scheduleLabel(context, a),
      ].join(' · ');
    }

    final choices = clock.alarms
        .where((a) => a.enabled && a.kind != 'test')
        .toList();
    final protected = choices.where((a) => a.guarded).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Group([
          if (clock.status.admin != 'absent') AdminSetting(clock),
          if (clock.status.admin == 'on')
            ListTile(
              leading: const Icon(Icons.phonelink_lock),
              title: const Text('Check Force stop'),
              subtitle: const Text(
                'In App info, check whether Force stop is grayed out. If it’s available, set a separate Clock backup.',
              ),
              trailing: const Icon(Icons.open_in_new_rounded, size: 19),
              onTap: () => attempt(context, () async {
                await channel.invokeMethod<void>('settings', {'kind': 'app'});
              }),
            ),
          SwitchListTile(
            secondary: const Icon(Icons.shield_outlined),
            title: const Text('Protect new alarms & naps'),
            subtitle: Text(
              'Use the default escape task for edits and cancellation. $protected of ${choices.length} active alarms protected.',
            ),
            value: clock.protectNew,
            onChanged: (v) async {
              clock.protectNew = v;
              if (!await attempt(context, clock.preferences)) {
                clock.protectNew = !v;
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.add_alarm),
            title: const Text('Separate Clock backup'),
            subtitle: Text(
              choices.isEmpty
                  ? 'Enable an alarm or nap first'
                  : 'Keep a second alarm if Daybreak is removed',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: choices.isEmpty
                ? null
                : () async {
                    final alarm = choices.length == 1
                        ? choices.single
                        : await choose<Alarm>(context, 'Back up which alarm?', {
                            for (final a in choices) a: label(a),
                          });
                    if (context.mounted && alarm != null) {
                      await clockBackup(context, clock, alarm);
                    }
                  },
          ),
          if (apple)
            ListTile(
              leading: const Icon(Icons.phonelink_lock),
              title: const Text('Prevent app deletion'),
              subtitle: const Text('Set up Screen Time on this iPhone'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => panel<void>(
                context,
                'Prevent app deletion',
                const Text(
                  'In iPhone Settings, open Screen Time → Content & Privacy Restrictions. Turn restrictions on, then choose iTunes & App Store Purchases → Deleting Apps → Don’t Allow.\n\nThis affects all apps. Return here and choose Allow to undo it. iOS still provides Stop on alarms.',
                ),
              ),
            ),
        ]),
        Hint(
          apple
              ? 'Protection applies inside Daybreak. The system Stop button stays available.'
              : 'Force stop can cancel Daybreak alarms. A backup saved in another Clock app runs separately. Check it there before bed.',
        ),
      ],
    );
  }
}

/// Clock intents carry a wall time and optional repeat weekdays, never a date.
/// Decline a one-off handoff if it would ring on the wrong day.
class ClockCopy {
  ClockCopy(this.time, this.days);
  final DateTime time;
  final List<int> days;

  factory ClockCopy.weekly(Alarm a, int delay) {
    final minutes = a.hour * 60 + a.minute + delay;
    final shift = minutes ~/ 1440;
    return ClockCopy(
      DateTime(2024, 1, 1, minutes ~/ 60, minutes % 60),
      [for (final day in a.days) (day - 1 + shift) % 7 + 1]..sort(),
    );
  }

  factory ClockCopy.once(DateTime due, int delay) {
    final target = due.add(Duration(minutes: delay));
    final rounded = target.subtract(
      Duration(
        seconds: target.second,
        milliseconds: target.millisecond,
        microseconds: target.microsecond,
      ),
    );
    return ClockCopy(
      rounded == target ? rounded : rounded.add(const Duration(minutes: 1)),
      [],
    );
  }

  bool canSend(DateTime now) =>
      days.isNotEmpty ||
      Alarm(hour: time.hour, minute: time.minute).next(now) == time;

  Json get arguments => {
    'hour': time.hour,
    'minute': time.minute,
    // Android Calendar.SUNDAY == 1. Daybreak stores ISO weekdays.
    'days': [for (final d in days) d % 7 + 1],
  };
}

Future<void> clockBackup(BuildContext context, Clock clock, Alarm alarm) async {
  final now = DateTime.now();
  final due =
      clock.status.next[alarm.id] ??
      (alarm.repeating ? alarm.next(now) : alarm.armed);
  var weekly = alarm.repeating;
  var delay = 5;
  await panel<void>(
    context,
    'Separate Clock backup',
    StatefulBuilder(
      builder: (c, change) {
        final copy = weekly
            ? ClockCopy.weekly(alarm, delay)
            : due == null
            ? null
            : ClockCopy.once(due, delay);
        final ready = copy != null && copy.canSend(DateTime.now());
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(alarm.name, style: Theme.of(c).textTheme.titleMedium),
            if (alarm.repeating)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Repeat weekly'),
                subtitle: const Text(
                  'Use regular days and ignore one-time changes',
                ),
                value: weekly,
                onChanged: (v) => change(() => weekly = v),
              ),
            const Caption('Minutes after alarm'),
            SegmentedButton<int>(
              segments: [
                for (final n in [0, 5, 10, 15])
                  ButtonSegment(value: n, label: Text(n == 0 ? 'Same' : '+$n')),
              ],
              selected: {delay},
              showSelectedIcon: false,
              onSelectionChanged: (values) =>
                  change(() => delay = values.first),
            ),
            const SizedBox(height: 20),
            if (copy != null)
              Group([
                ListTile(
                  leading: const Icon(Icons.alarm),
                  title: Text(
                    clockText(c, copy.time),
                    style: Theme.of(c).textTheme.headlineMedium,
                  ),
                  subtitle: Text(
                    weekly
                        ? scheduleLabel(c, Alarm()..days = copy.days)
                        : dayLabel(c, copy.time, DateTime.now()),
                  ),
                ),
              ]),
            const Hint(
              'This alarm rings even if you finish the challenge, skip a day, force-stop or remove Daybreak. Edit or delete it separately in Clock.',
            ),
            if (copy == null || !copy.time.isAfter(DateTime.now()) && !weekly)
              const Hint('Refresh your alarm before setting a backup.')
            else if (apple || !ready)
              Hint(
                weekly
                    ? 'In Clock, tap + in Alarms and set the time and repeat days above.'
                    : 'Set this date and time manually in Clock. If there’s no date picker, wait until this is the next occurrence of that time.',
              )
            else ...[
              const Hint(
                'Only the time, repeat days and a generic backup label go to your clock app. Check the result there.',
              ),
              FilledButton.icon(
                icon: const Icon(Icons.open_in_new),
                label: const Text('Set in Clock'),
                onPressed: () async {
                  if (!copy.canSend(DateTime.now())) {
                    change(() {});
                    return;
                  }
                  if (await attempt(
                        c,
                        () => channel.invokeMethod<void>(
                          'clockBackup',
                          copy.arguments,
                        ),
                      ) &&
                      c.mounted) {
                    Navigator.pop(c);
                  }
                },
              ),
            ],
          ],
        );
      },
    ),
  );
}

class RecoveryNotice extends StatelessWidget {
  const RecoveryNotice(this.clock, {super.key});
  final Clock clock;
  @override
  Widget build(BuildContext context) {
    final rules = clock.alarms.where((a) => a.enabled);
    final confirmed = rules.where(clock.confirmed).length;
    return Group([
      ListTile(
        leading: const Icon(Icons.restart_alt),
        title: const Text('Daybreak was force-stopped'),
        subtitle: Text(
          'Alarms may have been missed. $confirmed of ${rules.length} enabled alarms confirmed now. Check the next wake-up time.',
        ),
        trailing: IconButton(
          tooltip: 'Dismiss recovery notice',
          icon: const Icon(Icons.close),
          onPressed: () => attempt(context, () async {
            await channel.invokeMethod<void>('acknowledgeRecovery');
            await clock.refresh();
          }),
        ),
      ),
    ]);
  }
}
