import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import 'alarm.dart';
import 'clock.dart';
import 'challenges/exercises.dart';
import 'design.dart';
import 'ringing.dart';
import 'protection.dart';

Future<String?> pickTask(
  BuildContext context,
  Clock clock, {
  bool physical = false,
}) async {
  final choice = await panel<String>(
    context,
    'Choose a challenge',
    Builder(
      builder: (c) => Column(
        children: [
          ListTile(
            leading: const Icon(Icons.add_circle_outline),
            title: const Text('Pair a new target'),
            subtitle: const Text('QR code, barcode or NFC sticker'),
            onTap: () => Navigator.pop(c, 'new'),
          ),
          for (final t in clock.library.targets)
            ListTile(
              leading: Icon(taskIcon(clock, t.id)),
              title: Text(t.name),
              subtitle: Text(t.type.toUpperCase()),
              onTap: () => Navigator.pop(c, t.id),
            ),
          if (!physical)
            for (final e in exercises.entries)
              ListTile(
                leading: Icon(taskIcon(clock, e.key)),
                title: Text(e.value),
                onTap: () => Navigator.pop(c, e.key),
              ),
        ],
      ),
    ),
  );
  if (choice != 'new' || !context.mounted) {
    return choice == 'new' ? null : choice;
  }
  return (await clock.library.enroll(context))?.id;
}

Future<void> editEscape(BuildContext context, Clock clock, Alarm a) async {
  final draft = a.copy();
  await panel<void>(
    context,
    'Emergency escape',
    StatefulBuilder(
      builder: (c, change) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Group([
            for (final entry in escapes.entries)
              ListTile(
                leading: Icon(switch (entry.key) {
                  'codes' => Icons.pin_outlined,
                  'holds' => Icons.timer_outlined,
                  'math' => Icons.calculate_outlined,
                  _ => Icons.touch_app_outlined,
                }),
                title: Text(entry.value),
                subtitle: Text(switch (entry.key) {
                  'codes' => 'Enter changing three-digit codes',
                  'holds' => 'Hold and release in stages',
                  'math' => 'Solve mixed arithmetic',
                  _ => 'Confirm one prompt at a time',
                }),
                trailing: Icon(
                  draft.escape == entry.key
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: draft.escape == entry.key ? peach : muted,
                ),
                onTap: () => change(() => draft.escape = entry.key),
              ),
          ]),
          const Caption('Minimum effort'),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final seconds in const [15, 30, 60, 120, 300])
                ChoiceChip(
                  label: Text(escapeDurationLabel(seconds)),
                  selected: draft.escapeSeconds == seconds,
                  onSelected: (_) =>
                      change(() => draft.escapeSeconds = seconds),
                ),
            ],
          ),
          const Hint(
            'Works offline without a camera or tag. Mistakes only repeat the current step. A timed mute pauses sound without completing the alarm.',
          ),
          TextButton(
            onPressed: () => rehearse(c, clock, draft, escape: true),
            child: const Text('Try escape'),
          ),
          FilledButton(
            onPressed: () {
              a.escape = draft.escape;
              a.escapeSeconds = draft.escapeSeconds;
              Navigator.pop(c);
            },
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );
}

class RingControls extends StatelessWidget {
  const RingControls(this.rule, this.changed, {super.key});
  final Alarm rule;
  final VoidCallback changed;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (!apple) ...[
        ListTile(
          title: Text('Alarm volume · ${rule.volume}%'),
          subtitle: const Text(
            'Fixed while ringing. Android’s previous alarm volume returns afterward.',
          ),
        ),
        Slider(
          semanticFormatterCallback: (v) => '${v.round()} percent',
          min: 10,
          max: 100,
          divisions: 18,
          value: rule.volume.toDouble(),
          onChanged: (v) {
            rule.volume = v.round();
            if (rule.fadeStart > rule.volume) rule.fadeStart = rule.volume;
            changed();
          },
        ),
        SwitchListTile(
          title: const Text('Gradual volume'),
          subtitle: rule.fade
              ? Text('Start at ${rule.fadeStart}% · rise over 30 sec')
              : null,
          value: rule.fade,
          onChanged: (v) {
            rule.fade = v;
            changed();
          },
        ),
        if (rule.fade && rule.volume > 10)
          Slider(
            semanticFormatterCallback: (v) => '${v.round()} percent',
            min: 10,
            max: rule.volume.toDouble(),
            divisions: (rule.volume - 10) ~/ 5,
            value: rule.fadeStart.toDouble(),
            onChanged: (v) {
              rule.fadeStart = v.round();
              changed();
            },
          ),
      ],
      ListTile(
        title: Text(
          'One-time mute · ${switch (rule.muteSeconds) {
            0 => 'Off',
            30 => '30 seconds',
            60 => '1 minute',
            _ => '2 minutes',
          }}',
        ),
        subtitle: Text(
          apple
              ? 'During a challenge, sound resumes while Daybreak is open.'
              : 'Once per challenge, including snoozes and backup rings.',
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 16),
        child: SegmentedButton<int>(
          segments: [
            for (final n in [0, 30, 60, 120])
              ButtonSegment(
                value: n,
                label: Text(
                  n == 0
                      ? 'Off'
                      : n == 30
                      ? '30s'
                      : '${n ~/ 60}m',
                ),
              ),
          ],
          selected: {rule.muteSeconds},
          showSelectedIcon: false,
          onSelectionChanged: (s) {
            rule.muteSeconds = s.first;
            changed();
          },
        ),
      ),
    ],
  );
}

class ChallengeSettings extends StatefulWidget {
  const ChallengeSettings({
    required this.clock,
    required this.draft,
    super.key,
  });
  final Clock clock;
  final Alarm draft;
  @override
  State<ChallengeSettings> createState() => _ChallengeSettingsState();
}

class _ChallengeSettingsState extends State<ChallengeSettings> {
  Alarm get a => widget.draft;
  Clock get clock => widget.clock;
  Future<void> add({int? step, bool alternative = false}) async {
    final id = await pickTask(context, clock, physical: alternative);
    if (id == null || !mounted) return;
    if (a.steps.any((s) => s.contains(id))) {
      message(context, 'Choose a different task for this step.');
      return;
    }
    setState(() {
      if (step == null) {
        a.steps.add([id]);
      } else if (alternative) {
        a.steps[step].add(id);
      } else {
        a.steps[step] = [id];
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Wake-up challenge'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 5, 20, 42),
      children: [
        for (final (i, step) in a.steps.indexed) ...[
          if (a.steps.length > 1) Caption('Step ${i + 1}'),
          Group([
            for (final (j, id) in step.indexed)
              ListTile(
                leading: Icon(taskIcon(clock, id)),
                title: Text(clock.taskName(id)),
                subtitle: Text(
                  j > 0
                      ? 'Alternate target'
                      : clock.library.find(id)?.type.toUpperCase() ??
                            'No equipment',
                ),
                onTap: j == 0 ? () => add(step: i) : null,
                trailing: IconButton(
                  tooltip: 'Remove task',
                  onPressed: () => setState(() {
                    step.removeAt(j);
                    if (step.isEmpty) a.steps.removeAt(i);
                  }),
                  icon: const Icon(Icons.remove_circle_outline),
                ),
              ),
            if (!exercises.containsKey(step.first))
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('Allow another target'),
                onTap: () => add(step: i, alternative: true),
              ),
          ]),
        ],
        if (a.steps.any((s) => exercises.containsKey(s.first)))
          ListTile(
            leading: const Icon(Icons.tune),
            title: Text('Difficulty · ${a.difficulty.label}'),
            subtitle: Text(
              [
                for (final s in a.steps)
                  if (exercises.containsKey(s.first))
                    a.difficulty.description(s.first),
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final level = await choose(context, 'Challenge difficulty', {
                for (final d in Difficulty.values) d: d.label,
              }, selected: a.difficulty);
              if (mounted && level != null) {
                setState(() => a.difficulty = level);
              }
            },
          ),
        if (a.steps.length < 2)
          TextButton.icon(
            onPressed: () => add(),
            icon: const Icon(Icons.add),
            label: Text(a.challenge ? 'Add a second step' : 'Add a challenge'),
          ),
        if (!a.challenge)
          Hint(
            a.protected
                ? 'The protection task is still required.'
                : 'This alarm can be dismissed normally.',
          ),
        if (a.challenge) ...[
          const Caption('While I get up'),
          Group([
            for (final n in [0, 30, 60])
              ListTile(
                leading: Icon(
                  n == 0 ? Icons.volume_up_outlined : Icons.bedtime_outlined,
                ),
                title: Text(n == 0 ? 'Keep ringing' : 'Quiet for $n sec'),
                subtitle: Text(
                  n == 0
                      ? 'Until I finish the challenge'
                      : n == 30
                      ? 'Time to reach the bathroom'
                      : 'For a longer walk',
                ),
                trailing: Icon(
                  a.quietSeconds == n
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: a.quietSeconds == n ? peach : muted,
                ),
                onTap: () => setState(() => a.quietSeconds = n),
              ),
          ]),
          if (apple)
            const Hint(
              'Applies while Daybreak is open. iPhone controls the original alert and always offers Stop. In-app sound depends on media volume.',
            ),
          const Caption('Backup alarm'),
          Group([
            SwitchListTile(
              title: const Text('Ring again after 5 minutes'),
              subtitle: const Text('Once, only if unfinished'),
              value: a.backup,
              onChanged: (v) => setState(() => a.backup = v),
            ),
          ]),
          if (a.backup)
            const Hint(
              'Finishing the task or escape cancels the backup. Snoozing won’t delay it.',
            ),
          const Caption('If I can’t finish'),
          Group([
            ListTile(
              leading: const Icon(Icons.lock_open_rounded),
              title: const Text('Emergency escape'),
              subtitle: Text(
                '${escapes[a.escape]} · ${escapeDurationLabel(a.escapeSeconds)}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await editEscape(context, clock, a);
                if (mounted) setState(() {});
              },
            ),
          ]),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: () => rehearse(context, clock, a),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Silent rehearsal'),
          ),
        ],
      ],
    ),
  );
}

Future<void> configureChallenge(
  BuildContext context,
  Clock clock,
  Alarm a,
) async {
  if (!a.challenge) {
    final task = await pickTask(context, clock);
    if (task == null || !context.mounted) return;
    a.steps = [
      [task],
    ];
  }
  if (context.mounted) {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ChallengeSettings(clock: clock, draft: a),
      ),
    );
  }
  if (!a.challenge) {
    if (!a.protected) a.backup = false;
    a.travelAt = null;
  }
}

Future<void> editAlarm(
  BuildContext context,
  Clock clock, {
  Alarm? rule,
  bool duplicate = false,
}) async {
  if (rule != null &&
      !duplicate &&
      (await snoozeBlocks(context, clock, rule.id) || !context.mounted)) {
    return;
  }
  final draft = rule?.copy() ?? clock.draft();
  if (duplicate) {
    draft.id = uuid.v4();
    draft.clearException();
    draft.date = null;
  }
  draft.enabled = true;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => AlarmEditor(
        clock: clock,
        draft: draft,
        isNew: rule == null || duplicate,
      ),
    ),
  );
}

Future<void> scheduleTest(BuildContext context, Clock clock, Alarm rule) async {
  final test = rule.copy()
    ..id = uuid.v4()
    ..kind = 'test'
    ..protected = false
    ..label = 'Test alarm'
    ..enabled = true
    ..date = null
    ..days = []
    ..clearException()
    ..armed = DateTime.now().add(const Duration(seconds: 30));
  if (await attempt(context, () => clock.save(test)) && context.mounted) {
    message(context, 'Test scheduled in 30 seconds. Lock your phone now.');
  }
}

class AlarmEditor extends StatefulWidget {
  const AlarmEditor({
    required this.clock,
    required this.draft,
    required this.isNew,
    super.key,
  });
  final Clock clock;
  final Alarm draft;
  final bool isNew;
  @override
  State<AlarmEditor> createState() => _AlarmEditorState();
}

class _AlarmEditorState extends State<AlarmEditor> {
  Alarm get a => widget.draft;
  Clock get clock => widget.clock;
  bool busy = false;
  late final label = TextEditingController(text: a.label);
  @override
  void dispose() {
    label.dispose();
    super.dispose();
  }

  Future<void> time() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: a.hour, minute: a.minute),
    );
    if (t != null && mounted) {
      setState(() {
        a.hour = t.hour;
        a.minute = t.minute;
        a.clearException();
      });
    }
  }

  Future<void> date() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      firstDate: today,
      lastDate: DateTime(today.year + 20),
      initialDate: a.date != null && a.date!.isAfter(today) ? a.date : today,
    );
    if (picked != null && mounted) {
      setState(() {
        a.date = picked;
        a.days.clear();
        a.clearException();
      });
    }
  }

  Future<void> repeat() async {
    final value = await choose(context, 'Repeat', {
      0: 'Once',
      1: 'Specific date',
      2: 'Every day',
      3: 'Weekdays',
      4: 'Weekends',
    });
    if (!mounted || value == null) return;
    if (value == 1) {
      await date();
      return;
    }
    setState(() {
      a.clearException();
      a.date = null;
      a.days = switch (value) {
        2 => [1, 2, 3, 4, 5, 6, 7],
        3 => [1, 2, 3, 4, 5],
        4 => [6, 7],
        _ => [],
      };
    });
  }

  Future<void> deviceTone(BuildContext c, StateSetter change) async {
    await attempt(c, () async {
      final tones = await channel.invokeMapMethod<String, String>('tones');
      if (!c.mounted) return;
      if (tones == null || tones.isEmpty) {
        throw StateError('No additional alarm tones available.');
      }
      final uri = await choose(
        c,
        'Device alarm tones',
        tones,
        selected: a.sound,
      );
      if (uri == null || !c.mounted) return;
      change(() {
        a.sound = uri;
        a.toneName = tones[uri]!;
      });
      await channel.invokeMethod('preview', {'sound': uri});
    });
  }

  Future<void> sound() async {
    try {
      await panel<void>(
        context,
        'Sound',
        StatefulBuilder(
          builder: (c, change) => Column(
            children: [
              Group([
                for (final entry in sounds.entries)
                  ListTile(
                    leading: Icon(
                      a.sound == entry.key
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(entry.value),
                    trailing: apple && entry.key == 'default'
                        ? null
                        : IconButton(
                            tooltip: 'Preview',
                            icon: const Icon(Icons.play_circle_outline),
                            onPressed: () => attempt(
                              c,
                              () => channel.invokeMethod('preview', {
                                'sound': entry.key,
                              }),
                            ),
                          ),
                    onTap: () => change(() => a.sound = entry.key),
                  ),
                if (!apple) ...[
                  ListTile(
                    leading: Icon(
                      sounds.containsKey(a.sound)
                          ? Icons.library_music_outlined
                          : Icons.check_circle,
                    ),
                    title: Text(
                      sounds.containsKey(a.sound)
                          ? 'Device alarm tones'
                          : a.soundLabel,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => deviceTone(c, change),
                  ),
                  SwitchListTile(
                    title: const Text('Vibrate'),
                    value: a.vibrate,
                    onChanged: (v) => change(() => a.vibrate = v),
                  ),
                  if (a.vibrate)
                    ListTile(
                      title: const Text('Vibration pattern'),
                      subtitle: Text(
                        {
                          'double': 'Double beat',
                          'steady': 'Steady',
                          'quick': 'Quick pulses',
                        }[a.vibrationPattern]!,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        final option = await choose(c, 'Vibration pattern', {
                          'double': 'Double beat',
                          'steady': 'Steady',
                          'quick': 'Quick pulses',
                        }, selected: a.vibrationPattern);
                        if (option != null && c.mounted) {
                          change(() => a.vibrationPattern = option);
                        }
                      },
                    ),
                ],
                RingControls(a, () => change(() {})),
              ]),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Done'),
              ),
            ],
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {});
        await attempt(
          context,
          () => channel.invokeMethod('preview', {'sound': 'stop'}),
        );
      }
    }
  }

  Future<void> snooze() async {
    await panel<void>(
      context,
      'Snooze',
      StatefulBuilder(
        builder: (c, change) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Caption('Maximum snoozes'),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                for (final n in [0, 1, 2, 3, 5])
                  ButtonSegment(value: n, label: Text(n == 0 ? 'Off' : '$n')),
              ],
              selected: {a.snoozeLimit},
              onSelectionChanged: (s) => change(() => a.snoozeLimit = s.first),
            ),
            if (a.snoozeLimit > 0) ...[
              Caption('Duration · ${a.snoozeMinutes} min'),
              Slider(
                min: 1,
                max: 30,
                divisions: 29,
                value: a.snoozeMinutes.toDouble(),
                onChanged: (v) => change(() => a.snoozeMinutes = v.round()),
              ),
            ],
            if (a.needsTask && a.backup)
              const Hint(
                'The backup stays five minutes after the original alarm.',
              ),
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> save() async {
    setState(() => busy = true);
    a.label = label.text.trim();
    final ok = await saveAlarm(context, clock, a);
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final next = a.next(now);
    final start = MaterialLocalizations.of(context).firstDayOfWeekIndex;
    final weekdays = List.generate(7, (i) => (start + i + 6) % 7 + 1);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isNew ? 'New alarm' : 'Edit alarm'),
        actions: [
          TextButton(
            onPressed: busy ? null : () => scheduleTest(context, clock, a),
            child: const Text('Test'),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              children: [
                Semantics(
                  button: true,
                  label: 'Change time',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(32),
                    onTap: time,
                    child: Center(
                      child: Digits(
                        DateTime(2024, 1, 1, a.hour, a.minute),
                        size: 96,
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: TextButton.icon(
                        onPressed: repeat,
                        icon: const Icon(Icons.repeat_rounded, size: 18),
                        label: Text(scheduleLabel(context, a)),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Choose date',
                      onPressed: date,
                      icon: const Icon(
                        Icons.calendar_month_outlined,
                        color: peach,
                      ),
                    ),
                  ],
                ),
                LayoutBuilder(
                  builder: (context, b) => Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      for (final d in weekdays)
                        SizedBox(
                          width: b.maxWidth / 7 - .1,
                          height: 52,
                          child: Semantics(
                            selected: a.days.contains(d),
                            button: true,
                            label: DateFormat.EEEE(localeOf(context))
                                .format(DateTime(2024, 1, d)),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => setState(() {
                                a.date = null;
                                a.clearException();
                                if (!a.days.remove(d)) a.days.add(d);
                              }),
                              child: Center(
                                child: CircleAvatar(
                                  radius: 20,
                                  backgroundColor: a.days.contains(d)
                                      ? peach
                                      : card,
                                  foregroundColor: a.days.contains(d)
                                      ? navy
                                      : ink,
                                  child: Text(
                                    MaterialLocalizations.of(context)
                                        .narrowWeekdays[d % 7],
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Group([
                  TextField(
                    controller: label,
                    maxLength: 48,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.label_outline, color: peach),
                      hintText: 'Alarm label',
                      counterText: '',
                    ),
                    onChanged: (s) => a.label = s,
                  ),
                  ListTile(
                    leading: const Icon(Icons.music_note_outlined),
                    title: const Text('Sound'),
                    subtitle: Text(
                      apple
                          ? a.soundLabel
                          : '${a.soundLabel} · ${a.fade ? "${a.fadeStart}–" : ""}${a.volume}%',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: sound,
                  ),
                  ListTile(
                    leading: const Icon(Icons.snooze_outlined),
                    title: const Text('Snooze'),
                    subtitle: Text(
                      a.snoozeLimit == 0
                          ? 'Off'
                          : '${a.snoozeMinutes} min · ${a.snoozeLimit} allowed',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: snooze,
                  ),
                ]),
                const SizedBox(height: 16),
                Material(
                  color: const Color(0xff392b36),
                  borderRadius: BorderRadius.circular(22),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 18,
                    ),
                    leading: Icon(
                      a.challenge
                          ? taskIcon(clock, a.steps.first.first)
                          : Icons.alarm_on_rounded,
                      size: 30,
                    ),
                    title: Text(
                      a.challenge ? clock.stepsLabel(a) : 'Wake-up challenge',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      a.challenge
                          ? 'Tap to configure or rehearse'
                          : a.protected
                          ? 'Using the protection task'
                          : 'Off · dismiss normally',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await configureChallenge(context, clock, a);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
                if (a.challenge) ...[
                  Hint(
                    '${a.quietSeconds == 0 ? 'Keep ringing' : '${a.quietSeconds}s quiet start'}  ·  ${escapes[a.escape]} for ${escapeDurationLabel(a.escapeSeconds)} to escape',
                  ),
                  if (a.backup && next != null)
                    Hint(
                      'Backup at ${clockText(context, next.add(const Duration(minutes: 5)))} if unfinished.',
                    ),
                ],
                const SizedBox(height: 12),
                Group([
                  ProtectionSwitch(a, () => setState(() {})),
                  StrongProtection(a, () => setState(() {})),
                  if (a.protected) FollowUpSwitch(a, () => setState(() {})),
                  if (a.protected)
                    ListTile(
                      leading: const Icon(Icons.timer_outlined),
                      title: const Text('Protection & escape task'),
                      subtitle: Text(
                        '${escapes[a.escape]} · ${escapeDurationLabel(a.escapeSeconds)}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await editEscape(context, clock, a);
                        if (mounted) setState(() {});
                      },
                    ),
                ]),
                if (a.repeating && (!apple || a.challenge))
                  TextButton.icon(
                    onPressed: () async {
                      await nextOnly(context, a);
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.skip_next),
                    label: Text(
                      a.overrideAt != null || a.travelAt != null
                          ? 'Change next override'
                          : 'Next occurrence only',
                    ),
                  ),
                const SizedBox(height: 14),
                Text(
                  next == null || !next.isAfter(now)
                      ? 'Choose a future time'
                      : '${dayLabel(context, next, now)} · ${clockText(context, next)} · ${countdown(next, now)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: muted),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: busy || next == null || !next.isAfter(now)
                      ? null
                      : save,
                  child: Text(busy ? 'Scheduling…' : 'Save alarm'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> nextOnly(BuildContext context, Alarm a) async {
  final now = DateTime.now();
  final original = a.next(now, ordinary: true)!;
  final after = a.next(original, ordinary: true)!;
  final opt = await choose(
    context,
    '${dayLabel(context, original, now)} · ${clockText(context, original)}',
    {
      if (!apple) 'skip': 'Skip · resume ${dayLabel(context, after, now)}',
      if (!apple) 'time': 'Change this time only',
      if (a.challenge) 'travel': 'Travel · use math instead',
      if (a.overrideAt != null || a.travelAt != null)
        'reset': 'Restore regular schedule',
    },
  );
  if (!context.mounted || opt == null) return false;
  if (opt == 'time') {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(original),
    );
    if (!context.mounted || t == null) return false;
    final replacement = civil(original, t.hour, t.minute);
    if (!replacement.isAfter(now)) {
      message(context, 'Choose a time that’s still ahead.');
      return false;
    }
    a.clearException();
    a.overrideAt = original;
    a.replacement = replacement;
  } else {
    a.clearException();
    if (opt == 'skip') a.overrideAt = original;
    if (opt == 'travel') a.travelAt = original;
  }
  return true;
}
