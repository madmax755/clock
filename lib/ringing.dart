import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'alarm.dart';
import 'clock.dart';
import 'design.dart';
import 'challenges/challenges.dart';

Future<void> rehearse(
  BuildContext context,
  Clock clock,
  Alarm alarm, {
  bool escape = false,
}) async {
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (context) => Ringing(
        clock: clock,
        rule: alarm.copy(),
        event: Firing({'id': alarm.id, 'occurrence': uuid.v4()}),
        practice: true,
        startEscape: escape,
      ),
    ),
  );
}

class Ringing extends StatefulWidget {
  const Ringing({
    super.key,
    required this.clock,
    required this.rule,
    required this.event,
    this.practice = false,
    this.startEscape = false,
  });
  final Clock clock;
  final Alarm rule;
  final Firing event;
  final bool practice, startEscape;
  @override
  State<Ringing> createState() => _RingingState();
}

enum _Phase { ready, task, escape }

class _RingingState extends State<Ringing> {
  late final Alarm rule = widget.rule;
  late final List<List<String>> steps = widget.event.travel
      ? [
          ['math'],
        ]
      : rule.steps;
  late _Phase phase = widget.startEscape ? _Phase.escape : _Phase.ready;
  int step = 0;
  late final String progressKey = 'step.${widget.event.occurrence}';
  Firing get event => widget.event;
  bool busy = false, loading = false;
  String? error;
  bool? retryEscape;
  Future<bool>? pendingSilence;
  Future<void> silence() async {
    pendingSilence = command('silence');
    await pendingSilence;
    pendingSilence = null;
  }

  late final Timer ticker;
  @override
  void initState() {
    super.initState();
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    if (!widget.practice && steps.length > 1) {
      loading = true;
      _restore();
    }
  }

  Future<void> _restore() async {
    try {
      final n = await widget.clock.prefs.getInt(progressKey) ?? 0;
      if (mounted && n >= 0 && n < steps.length) step = n;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    ticker.cancel();
    super.dispose();
  }

  Future<bool> command(String action, {String? outcome}) async {
    if (busy) return false;
    if (widget.practice) {
      if (action == 'finish' || action == 'snooze') {
        message(context, 'Practice complete · ${outcome ?? 'Snoozed'}');
        Navigator.pop(context);
      }
      return true;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.clock.action(event, action, outcome: outcome);
      return true;
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> complete({bool escaped = false}) async {
    if (pendingSilence != null) await pendingSilence;
    if (!mounted || busy) return;
    unawaited(HapticFeedback.mediumImpact());
    if (!escaped && step + 1 < steps.length) {
      if (!widget.practice) {
        setState(() => busy = true);
        try {
          await widget.clock.prefs.setInt(progressKey, step + 1);
        } catch (e) {
          if (mounted) setState(() => error = errorText(e));
        } finally {
          if (mounted) setState(() => busy = false);
        }
      }
      if (mounted) {
        setState(() {
          step++;
          phase = _Phase.ready;
        });
      }
      return;
    }
    final done = await command(
      'finish',
      outcome: escaped
          ? 'Escaped'
          : steps.isEmpty
          ? 'Dismissed'
          : 'Completed',
    );
    if (!done && mounted) {
      setState(() {
        retryEscape = escaped;
        phase = _Phase.ready;
      });
    }
  }

  Future<void> start(_Phase target) async {
    if (target == _Phase.task &&
        rule.quietSeconds > 0 &&
        event.quietUntil == null &&
        !event.silent) {
      await command('quiet');
    }
    if (mounted) setState(() => phase = target);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final until =
        ((event.quietUntil?.difference(now).inMilliseconds ?? 0) / 1000).ceil();
    final challenge = steps.isNotEmpty;
    final timed = !challenge && rule.protected;
    final task = challenge ? steps[step].first : '';
    final title = challenge
        ? steps[step].map(widget.clock.taskName).join(' or ')
        : rule.name;
    final type = widget.clock.library.find(task)?.type;
    final remaining = rule.snoozeLimit - event.snoozes;
    final sub = switch (type) {
      'nfc' => 'Hold your phone close to the sticker when prompted.',
      'barcode' ||
      'qr' => 'Use your camera to scan ${widget.clock.taskName(task)}.',
      _ =>
        challenge
            ? 'Complete this task to end your alarm.'
            : timed
            ? '${escapes[rule.escape]} · ${escapeDurationLabel(rule.escapeSeconds)} to dismiss'
            : 'Ready when you are.',
    };
    return PopScope(
      canPop: widget.practice,
      child: Scaffold(
        body: Stack(
          children: [
            if (phase == _Phase.ready)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: double.infinity,
                    height: MediaQuery.sizeOf(context).height * .49,
                    child: CustomPaint(painter: Sunrise(now.hour)),
                  ),
                ),
              ),
            SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          if (widget.practice)
                            IconButton(
                              tooltip: 'Close practice',
                              onPressed: () => Navigator.pop(context),
                              icon: const Icon(Icons.close),
                            ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Text(
                                widget.practice
                                    ? 'Silent practice'
                                    : event.backup
                                    ? 'Backup alarm'
                                    : rule.kind == 'test'
                                    ? 'Test alarm'
                                    : rule.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          if ((challenge || timed) &&
                              !widget.practice &&
                              !event.silent &&
                              !event.muteUsed &&
                              until <= 0 &&
                              rule.muteSeconds > 0)
                            TextButton.icon(
                              onPressed: busy ? null : silence,
                              icon: const Icon(Icons.volume_off_rounded),
                              label: Text(
                                'Mute ${rule.muteSeconds < 60 ? "30s" : "${rule.muteSeconds ~/ 60} min"}',
                              ),
                            ),
                        ],
                      ),
                      if (!widget.practice &&
                          widget.clock.status.active.length > 1)
                        Text(
                          '1 of ${widget.clock.status.active.length} alarms',
                        ),
                      if (retryEscape != null)
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => complete(escaped: retryEscape!),
                          child: const Text('Retry dismissal'),
                        ),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      if (until > 0 && !event.silent)
                        Text(
                          'Sound resumes in ${until}s',
                          style: const TextStyle(color: peach),
                        ),
                      if (steps.length > 1 && phase != _Phase.escape)
                        Text('Task ${step + 1} of ${steps.length}'),
                      Expanded(
                        child: switch (phase) {
                          _Phase.ready => LayoutBuilder(
                            builder: (c, b) => SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: b.maxHeight,
                                ),
                                child: Column(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceEvenly,
                                  children: [
                                    Column(
                                      children: [
                                        Digits(now, size: 100),
                                        Text(
                                          rule.kind == 'nap'
                                              ? 'Time to get up'
                                              : now.hour < 12
                                              ? 'Good morning'
                                              : now.hour < 18
                                              ? 'Good afternoon'
                                              : 'Good evening',
                                          style: Theme.of(c)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                      ],
                                    ),
                                    SizedBox(
                                      height: MediaQuery.sizeOf(c).height * .09,
                                    ),
                                    Column(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(21),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: card,
                                            boxShadow: [
                                              BoxShadow(
                                                spreadRadius: 11,
                                                color: peach.withValues(
                                                  alpha: .1,
                                                ),
                                              ),
                                            ],
                                          ),
                                          child: Icon(
                                            challenge
                                                ? taskIcon(widget.clock, task)
                                                : Icons.wb_sunny_outlined,
                                            color: peach,
                                            size: 53,
                                          ),
                                        ),
                                        const SizedBox(height: 25),
                                        Text(
                                          title,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            fontSize: 31,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -1,
                                          ),
                                        ),
                                        Text(
                                          sub,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: muted,
                                            fontSize: 17,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        FilledButton.icon(
                                          onPressed: busy || loading
                                              ? null
                                              : () => challenge
                                                    ? start(_Phase.task)
                                                    : timed
                                                    ? start(_Phase.escape)
                                                    : complete(),
                                          icon: Icon(
                                            challenge
                                                ? taskIcon(widget.clock, task)
                                                : Icons.check,
                                          ),
                                          label: Text(
                                            timed
                                                ? 'Start protection task'
                                                : !challenge
                                                ? 'Dismiss'
                                                : type == 'nfc'
                                                ? 'Scan tag'
                                                : type != null
                                                ? 'Scan code'
                                                : 'Start task',
                                          ),
                                        ),
                                        if (remaining > 0 && !event.backup) ...[
                                          const SizedBox(height: 12),
                                          FilledButton.tonal(
                                            onPressed: busy
                                                ? null
                                                : () => command('snooze'),
                                            child: Text(
                                              'Snooze ${rule.snoozeMinutes} min · $remaining left',
                                            ),
                                          ),
                                        ],
                                        if ((challenge || timed) &&
                                            rule.backup &&
                                            !event.backup)
                                          const Hint(
                                            'Snoozing won’t delay the backup.',
                                          ),
                                        if (!challenge)
                                          const SizedBox(height: 16),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          _Phase.task => ChallengeTask(
                            key: ValueKey(step),
                            task: task,
                            difficulty: rule.difficulty,
                            alternatives: steps[step].skip(1).toList(),
                            library: widget.clock.library,
                            onComplete: () => complete(),
                          ),
                          _Phase.escape => EscapeTask(
                            method: rule.escape,
                            seconds: rule.escapeSeconds,
                            occurrence: event.occurrence,
                            onComplete: () => complete(escaped: !timed),
                          ),
                        },
                      ),
                      if (challenge || phase == _Phase.escape)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: phase == _Phase.escape
                              ? TextButton(
                                  onPressed: () =>
                                      setState(() => phase = _Phase.ready),
                                  child: const Text('Back to alarm'),
                                )
                              : TextButton(
                                  onPressed: busy
                                      ? null
                                      : () => start(_Phase.escape),
                                  child: const Text(
                                    'Emergency escape',
                                    style: TextStyle(
                                      color: ink,
                                      decoration: TextDecoration.underline,
                                    ),
                                  ),
                                ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
