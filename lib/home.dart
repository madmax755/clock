import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'alarm.dart';
import 'clock.dart';
import 'design.dart';
import 'editor.dart';
import 'challenges/challenges.dart';
import 'ringing.dart';
import 'protection.dart';

class Home extends StatefulWidget {
  const Home(this.clock, {super.key});
  final Clock clock;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int page = 0;
  Clock get clock => widget.clock;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: IndexedStack(
      index: page,
      children: [
        AlarmList(clock: clock, onSettings: () => setState(() => page = 2)),
        ChallengeLibraryPage(
          library: clock.library,
          linkedAlarms: clock.linked,
        ),
        Settings(clock),
      ],
    ),
    bottomNavigationBar: NavigationBarTheme(
      data: NavigationBarThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: s.contains(WidgetState.selected) ? peach : muted,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            color: s.contains(WidgetState.selected) ? peach : muted,
          ),
        ),
      ),
      child: NavigationBar(
        selectedIndex: page,
        indicatorColor: Colors.transparent,
        backgroundColor: navy,
        height: 74,
        onDestinationSelected: (n) => setState(() => page = n),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.alarm_rounded),
            label: 'Alarms',
          ),
          NavigationDestination(
            icon: Icon(Icons.bolt_outlined),
            label: 'Challenges',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'Settings',
          ),
        ],
      ),
    ),
  );
}

class Settings extends StatelessWidget {
  const Settings(this.clock, {super.key});
  final Clock clock;
  @override
  Widget build(BuildContext context) {
    final s = clock.status;
    Widget check(String name, String key, bool good, String info) => ListTile(
      leading: Icon(
        good ? Icons.check_circle_outline : Icons.warning_amber_rounded,
        color: good ? const Color(0xff94d6bf) : peach,
      ),
      title: Text(name),
      subtitle: Text(info),
      trailing: const Icon(Icons.open_in_new_rounded, size: 19),
      onTap: () => attempt(context, () async {
        if (!good && key == 'exact' && !apple) {
          await channel.invokeMethod('request');
        } else {
          await channel.invokeMethod('settings', {'kind': key});
        }
        await clock.refresh();
      }),
    );
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 30),
            children: [
              const Text(
                'Settings',
                style: TextStyle(
                  fontSize: 32,
                  letterSpacing: -1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Caption('Wake-up protection'),
              ProtectionSettings(clock),
              const Caption('Alarm readiness'),
              if (clock.problem != null) Hint(clock.problem!),
              Group([
                check(
                  apple ? 'AlarmKit' : 'Exact alarms',
                  'exact',
                  s.authorized,
                  s.authorized ? 'Access granted' : 'Allow alarm access',
                ),
                if (!apple) ...[
                  check(
                    'Notifications',
                    'notifications',
                    s.notifications,
                    s.notifications ? 'Enabled' : 'Enable alarm notifications',
                  ),
                  check(
                    'Lock screen',
                    'fullScreen',
                    s.fullScreen,
                    s.fullScreen
                        ? 'Full-screen alerts allowed'
                        : 'Use the notification to open the alarm',
                  ),
                  check(
                    'Alarm volume',
                    'sound',
                    s.audible,
                    s.audible ? 'Above zero' : 'Turn up your alarm volume',
                  ),
                ],
                ListTile(
                  leading: const Icon(Icons.sync),
                  title: const Text('Check again'),
                  onTap: () async {
                    await Future.wait([clock.refresh(), clock.library.load()]);
                    if (context.mounted) {
                      message(context, clock.problem ?? 'Readiness updated');
                    }
                  },
                ),
              ]),
              Hint(
                apple
                    ? 'AlarmKit can ring through Silent and Focus. Keep Daybreak visible and unlocked in iOS. Stop silences the alert, even with a challenge.'
                    : 'Check Do Not Disturb and alarm volume. Force-stopping the app can cancel alarms. Reopen Daybreak after a force-stop.',
              ),
              if (s.warning != null) Hint(s.warning!),
              const Caption('Try it tonight'),
              Group([
                ListTile(
                  leading: const Icon(Icons.alarm_add),
                  title: const Text('Test alarm in 30 seconds'),
                  subtitle: Text(
                    clock.lastTest ?? 'Lock your phone to check the sound',
                  ),
                  onTap: () => scheduleTest(context, clock, clock.draft()),
                ),
              ]),
              const Hint(
                'Use Test in the editor to include a challenge. Only tests finished inside the app are recorded.',
              ),
              const Caption('Preferences'),
              Group([
                ListTile(
                  leading: const Icon(Icons.lock_open_rounded),
                  title: const Text('Default escape'),
                  subtitle: Text(
                    '${escapes[clock.defaultEscape]} · ${escapeDurationLabel(clock.defaultSeconds)}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final a = clock.draft();
                    await editEscape(context, clock, a);
                    if (!context.mounted) return;
                    clock.defaultEscape = a.escape;
                    clock.defaultSeconds = a.escapeSeconds;
                    await attempt(context, clock.preferences);
                  },
                ),
                SwitchListTile(
                  title: const Text('Dim bedside display'),
                  subtitle: const Text('Reduce brightness inside Daybreak'),
                  value: clock.dim,
                  onChanged: (v) {
                    clock.dim = v;
                    attempt(context, clock.preferences);
                  },
                ),
              ]),
              const Caption('About'),
              const Hint(
                'Alarms and targets stay on this phone. No sign-in or internet connection is needed to wake up.',
              ),
              ListTile(
                title: const Text('Open-source licenses'),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Daybreak',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AlarmList extends StatefulWidget {
  const AlarmList({required this.clock, required this.onSettings, super.key});
  final Clock clock;
  final VoidCallback onSettings;
  @override
  State<AlarmList> createState() => _AlarmListState();
}

class _AlarmListState extends State<AlarmList> {
  Clock get clock => widget.clock;
  late final Timer ticker;
  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (clock.alarms.any(
            (a) =>
                a.enabled &&
                clock.confirmed(a) &&
                (clock.status.next[a.id] ?? (a.repeating ? null : a.armed))
                        ?.isBefore(DateTime.now()) ==
                    true,
          ) &&
          ticker.tick % 10 == 0) {
        unawaited(clock.refresh());
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    ticker.cancel();
    super.dispose();
  }

  Future<void> save(Alarm draft) => saveAlarm(context, clock, draft);
  Future<void> changeNext(Alarm a) async {
    final draft = a.copy();
    if (!await nextOnly(context, draft) || !mounted) return;
    if (await saveAlarm(context, clock, draft) && mounted) {
      final t = draft.next(DateTime.now())!;
      message(
        context,
        'Next · ${dayLabel(context, t, DateTime.now())} at ${clockText(context, t)}',
        action: SnackBarAction(label: 'Undo', onPressed: () => save(a)),
      );
    }
  }

  Future<void> remove(Alarm a) async {
    if (await saveAlarm(context, clock, a, delete: true) && mounted) {
      message(
        context,
        '${a.name} removed',
        action: SnackBarAction(label: 'Undo', onPressed: () => save(a)),
      );
    }
  }

  Future<void> options(Alarm a) async {
    final locked = clock.snoozed(a.id);
    final choice = await choose(context, a.name, {
      if (!locked) 'edit': 'Edit alarm',
      if (!locked && a.repeating && a.enabled && (!apple || a.challenge))
        'once': 'Next occurrence only',
      if (a.enabled) 'clock': 'Separate Clock backup',
      'duplicate': 'Duplicate',
      if (a.challenge) 'practice': 'Rehearse challenge',
      'test': 'Test in 30 seconds',
      if (!locked) 'delete': 'Delete alarm',
    });
    if (!mounted) return;
    switch (choice) {
      case 'edit':
        await editAlarm(context, clock, rule: a);
      case 'clock':
        await clockBackup(context, clock, a);
      case 'duplicate':
        await editAlarm(context, clock, rule: a, duplicate: true);
      case 'once':
        await changeNext(a);
      case 'practice':
        await rehearse(context, clock, a);
      case 'test':
        await scheduleTest(context, clock, a);
      case 'delete':
        await remove(a);
    }
  }

  Future<void> nap() async {
    final draft = clock.draft()
      ..kind = 'nap'
      ..label = 'Quick nap';
    int minutes = 20;
    await panel<void>(
      context,
      'Quick nap',
      StatefulBuilder(
        builder: (c, change) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<int>(
              segments: [
                for (final n in [10, 20, 30])
                  ButtonSegment(value: n, label: Text('$n min')),
              ],
              selected: {
                if ([10, 20, 30].contains(minutes)) minutes,
              },
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              onSelectionChanged: (s) {
                if (s.isNotEmpty) change(() => minutes = s.first);
              },
            ),
            Row(
              children: [
                IconButton(
                  tooltip: 'One minute less',
                  onPressed: minutes > 1 ? () => change(() => minutes--) : null,
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: Slider(
                    min: 1,
                    max: 180,
                    divisions: 179,
                    value: minutes.toDouble(),
                    onChanged: (v) => change(() => minutes = v.round()),
                  ),
                ),
                IconButton(
                  tooltip: 'One minute more',
                  onPressed: minutes < 180
                      ? () => change(() => minutes++)
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            Group([
              ListTile(
                leading: const Icon(Icons.bolt_outlined),
                title: Text(
                  draft.challenge
                      ? clock.stepsLabel(draft)
                      : 'Wake-up challenge',
                ),
                subtitle: Text(draft.challenge ? 'Tap to change' : 'Off'),
                onTap: () async {
                  await configureChallenge(c, clock, draft);
                  if (c.mounted) change(() {});
                },
              ),
              ExpansionTile(
                title: const Text('Volume & mute'),
                leading: const Icon(Icons.volume_up_outlined),
                children: [RingControls(draft, () => change(() {}))],
              ),
              ProtectionSwitch(draft, () => change(() {})),
              StrongProtection(draft, () => change(() {})),
              if (draft.protected) FollowUpSwitch(draft, () => change(() {})),
            ]),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                draft.armed = DateTime.now().add(Duration(minutes: minutes));
                if (await attempt(c, () => clock.save(draft)) && c.mounted) {
                  Navigator.pop(c);
                }
              },
              child: Text(
                'Nap $minutes min · ${clockText(c, DateTime.now().add(Duration(minutes: minutes)))}',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget temporary(Alarm a) {
    final t = clock.time(a, DateTime.now());
    final locked = clock.snoozed(a.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Group([
        ListTile(
          leading: Icon(a.kind == 'nap' ? Icons.bedtime_outlined : Icons.alarm),
          title: Text(a.guarded ? '${a.name} · Protected' : a.name),
          subtitle: Text(
            t == null
                ? 'Not scheduled'
                : '${locked ? 'Snoozed · ' : ''}${clockText(context, t)} · ${countdown(t, DateTime.now())}',
          ),
          trailing: locked
              ? const Icon(Icons.snooze)
              : IconButton(
                  tooltip: 'Cancel ${a.name}',
                  onPressed: () => remove(a),
                  icon: const Icon(Icons.close),
                ),
        ),
        if (a.kind == 'nap' && t != null && !locked)
          TextButton(
            onPressed: () =>
                save(a.copy()..armed = t.add(const Duration(minutes: 5))),
            child: const Text('Extend 5 minutes'),
          ),
      ]),
    );
  }

  Widget entry(Alarm a, DateTime now) {
    final missed = a.enabled && !clock.confirmed(a);
    final override =
        a.overrideAt?.isAfter(now) == true ||
        a.replacement?.isAfter(now) == true;
    final travel = a.travelAt?.isAfter(now) == true;
    final locked = clock.snoozed(a.id);
    final again = clock.status.next[a.id];
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Material(
        color: card,
        borderRadius: BorderRadius.circular(23),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => editAlarm(context, clock, rule: a),
          onLongPress: () => options(a),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(19, 12, 6, 13),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Digits(
                        DateTime(2024, 1, 1, a.hour, a.minute),
                        size: 36,
                        weight: FontWeight.w500,
                        color: a.enabled ? ink : muted,
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          if (a.guarded) ...[
                            const Icon(
                              Icons.shield_outlined,
                              size: 16,
                              color: peach,
                              semanticLabel: 'Protected',
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (a.challenge) ...[
                            Icon(
                              taskIcon(clock, a.steps.first.first),
                              size: 16,
                              color: peach,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              [
                                if (a.label.isNotEmpty) a.name,
                                scheduleLabel(context, a),
                              ].join(' · '),
                              style: const TextStyle(
                                color: muted,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (locked)
                        Text(
                          again == null
                              ? 'Snoozed · locked until finished'
                              : 'Snoozed until ${clockText(context, again)} · locked until finished',
                          style: const TextStyle(color: peach),
                        ),
                      if (missed)
                        const Text(
                          'Not scheduled · tap to retry',
                          style: TextStyle(color: peach),
                        ),
                      if (a.enabled && (override || travel))
                        Text(
                          travel
                              ? 'Travel · math instead'
                              : a.replacement == null
                              ? 'Skipping next alarm'
                              : 'Next time · ${clockText(context, a.replacement!)}',
                          style: const TextStyle(color: peach),
                        ),
                    ],
                  ),
                ),
                Semantics(
                  label: 'Enable ${a.name}',
                  child: Switch(
                    value: a.enabled,
                    onChanged: locked
                        ? null
                        : (v) {
                            if (v &&
                                a.date != null &&
                                !(a.next(now)?.isAfter(now) ?? false)) {
                              editAlarm(context, clock, rule: a);
                            } else {
                              save(a.copy()..enabled = v);
                            }
                          },
                  ),
                ),
                IconButton(
                  tooltip: 'Options for ${a.name}',
                  onPressed: () => options(a),
                  icon: const Icon(Icons.more_vert_rounded, color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final times = {
      for (final a in clock.alarms)
        if (clock.time(a, now) case final DateTime t when t.isAfter(now)) a: t,
    };
    final ordered = times.keys.toList()
      ..sort((a, b) => times[a]!.compareTo(times[b]!));
    final first = ordered.firstOrNull;
    final t = times[first];
    final rules = clock.alarms.where((a) => a.kind == 'alarm').toList()
      ..sort((a, b) {
        if (a.enabled != b.enabled) return a.enabled ? -1 : 1;
        return (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute);
      });
    final top = MediaQuery.paddingOf(context).top;
    final s = clock.status;
    final warning =
        clock.problem ??
        clock.library.storageError ??
        s.warning ??
        (clock.alarms.any((a) => a.enabled)
            ? !s.authorized || !s.notifications
                  ? 'Check alarm permissions'
                  : !s.audible
                  ? 'Alarm volume is off'
                  : !s.fullScreen
                  ? 'Lock-screen alerts are limited'
                  : null
            : null);
    return RefreshIndicator(
      onRefresh: clock.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          Stack(
            children: [
              Positioned.fill(child: CustomPaint(painter: Sunrise(now.hour))),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(22, top + 10, 22, 13),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Alarms',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 32,
                                  letterSpacing: -1.3,
                                ),
                              ),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'Alarm settings',
                              onPressed: widget.onSettings,
                              icon: const Icon(Icons.settings_outlined),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white12,
                                foregroundColor: ink,
                              ),
                            ),
                            const SizedBox(width: 9),
                            IconButton.filled(
                              tooltip: 'Add alarm',
                              iconSize: 29,
                              onPressed: () => editAlarm(context, clock),
                              icon: const Icon(Icons.add),
                            ),
                          ],
                        ),
                        const SizedBox(height: 27),
                        Text(
                          t == null ? 'LOCAL TIME' : 'NEXT ALARM',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                          ),
                        ),
                        Digits(t ?? now, size: 96),
                        Text(
                          t == null
                              ? 'No upcoming alarms'
                              : '${dayLabel(context, t, now)} · ${countdown(t, now)}',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            shadows: [
                              Shadow(color: Color(0x99000000), blurRadius: 6),
                            ],
                          ),
                        ),
                        const SizedBox(height: 78),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: ink,
                            backgroundColor: navy.withValues(alpha: .65),
                            side: const BorderSide(color: Colors.white24),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 11,
                            ),
                          ),
                          onPressed: () => first == null
                              ? editAlarm(context, clock)
                              : first.kind == 'alarm'
                              ? options(first)
                              : remove(first),
                          icon: Icon(
                            first == null
                                ? Icons.add
                                : clock.snoozed(first.id)
                                ? Icons.snooze
                                : first.kind != 'alarm'
                                ? Icons.close
                                : first.challenge
                                ? taskIcon(clock, first.steps.first.first)
                                : Icons.alarm,
                            size: 19,
                          ),
                          label: Text(
                            first == null
                                ? 'Set an alarm'
                                : clock.snoozed(first.id)
                                ? 'Snoozed · ${first.name}'
                                : first.kind != 'alarm'
                                ? 'Cancel ${first.name}'
                                : first.travelAt == t
                                ? 'Mental math · travel'
                                : first.challenge
                                ? clock.stepsLabel(first)
                                : first.name,
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (s.recovered) RecoveryNotice(clock),
                    if (warning != null)
                      ListTile(
                        leading: const Icon(Icons.warning_amber_rounded),
                        title: Text(warning),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: widget.onSettings,
                      ),
                    if (first != null &&
                        first.backup &&
                        first.needsTask &&
                        first.armed != null &&
                        t != null &&
                        first.next(now) == t)
                      Text(
                        'Backup at ${clockText(context, t.add(const Duration(minutes: 5)))} if unfinished',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: muted),
                      ),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'My alarms',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.6,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: nap,
                          icon: const Icon(Icons.bedtime_outlined, size: 18),
                          label: const Text('Quick nap'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final a in clock.alarms)
                      if (a.kind != 'alarm') temporary(a),
                    for (final a in rules) entry(a, now),
                    if (rules.isEmpty)
                      Group([
                        ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 12,
                          ),
                          leading: const Icon(Icons.alarm_add, size: 29),
                          title: const Text('Create your first alarm'),
                          subtitle: const Text(
                            'Pick a time, add repeat days or try a wake-up challenge.',
                          ),
                          onTap: () => editAlarm(context, clock),
                        ),
                      ]),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
