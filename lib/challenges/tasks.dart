import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library.dart';
import 'exercises.dart';
import 'scanner.dart';

/// A single challenge step. The host owns the always-available escape and
/// knows how to advance a sequence or finish the alarm.
class ChallengeTask extends StatefulWidget {
  const ChallengeTask({
    super.key,
    required this.task,
    required this.library,
    required this.onComplete,
    this.difficulty = Difficulty.hard,
    this.alternatives = const [],
  });
  final Difficulty difficulty;
  final String task;
  final List<String> alternatives;
  final TargetLibrary library;
  final VoidCallback onComplete;

  @override
  State<ChallengeTask> createState() => _ChallengeTaskState();
}

class _ChallengeTaskState extends State<ChallengeTask> {
  String? _choice;
  bool _finished = false;

  @override
  Widget build(BuildContext context) {
    if (const ['math', 'memory', 'taps'].contains(widget.task)) {
      return _Puzzle(
        method: widget.task,
        difficulty: widget.difficulty,
        onComplete: widget.onComplete,
      );
    }
    final available = {
      widget.task,
      ...widget.alternatives,
    }.map(widget.library.find).whereType<ScanTarget>().toList();
    if (available.isEmpty) {
      return const SingleChildScrollView(
        padding: EdgeInsets.all(24),
        child: Text(
          'This target is missing. Use emergency escape, then pair the target again.',
          textAlign: TextAlign.center,
        ),
      );
    }
    final selected =
        available.where((e) => e.id == _choice).firstOrNull ?? available.first;
    return Column(
      children: [
        if (available.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (final target in available)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(target.name),
                      selected: target.id == selected.id,
                      onSelected: (_) => setState(() => _choice = target.id),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: ScanPanel(
            key: ValueKey(selected.id),
            type: selected.type,
            name: selected.name,
            onRead: (raw) async {
              if (!mounted || _finished) return false;
              // Targets of the same type share the live scan, even without
              // selecting another chip. Switching chip also swaps reader type.
              for (final target in available.where(
                (e) => e.type == selected.type,
              )) {
                if (await widget.library.verify(target, raw)) {
                  if (mounted && !_finished) {
                    _finished = true;
                    HapticFeedback.mediumImpact();
                    widget.onComplete();
                  }
                  return true;
                }
              }
              return false;
            },
          ),
        ),
      ],
    );
  }
}

class EscapeTask extends StatelessWidget {
  const EscapeTask({
    super.key,
    required this.method,
    required this.seconds,
    required this.occurrence,
    required this.onComplete,
  });

  final String method, occurrence;
  final int seconds;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) => _Puzzle(
    key: ValueKey((occurrence, method, seconds)),
    method: const ['holds', 'math', 'codes', 'taps'].contains(method)
        ? method
        : 'codes',
    seconds: seconds,
    occurrence: occurrence,
    onComplete: onComplete,
  );
}

class _Puzzle extends StatefulWidget {
  const _Puzzle({
    super.key,
    required this.method,
    required this.onComplete,
    this.difficulty = Difficulty.hard,
    this.seconds,
    this.occurrence,
  });
  final String method;
  final VoidCallback onComplete;
  final Difficulty difficulty;
  final int? seconds;
  final String? occurrence;

  @override
  State<_Puzzle> createState() => _PuzzleState();
}

class _PuzzleState extends State<_Puzzle> with WidgetsBindingObserver {
  static const _progressKey = 'daybreak.escape.v1';
  final _random = Random();
  late final _deck = MathDeck(_random);
  final _tiles = List.generate(9, (i) => i + 1);
  int _target = 0;
  final _scroll = ScrollController();
  Timer? _pace;
  Timer? _reveal;
  String _prompt = '', _answer = '', _entry = '';
  int _step = 0, _remaining = 0;
  bool _wrong = false, _ready = false, _memorize = false;
  bool _accepted = false, _done = false, _holding = false;
  int? _pointer;
  SharedPreferences? _prefs;
  Map<String, dynamic> _progress = {};

  String get _token =>
      '${widget.occurrence}/${widget.method}/${widget.seconds}';
  bool get _timed => widget.occurrence != null;
  bool get _hold => widget.method == 'holds';
  bool get _taps => widget.method == 'taps';
  int get _interval => _timed
      ? (_hold || widget.method == 'math' ? 5 : 3)
      : _taps
      ? 2
      : 0;
  int get _rounds => _timed
      ? (max(widget.seconds!, 15) / _interval).ceil()
      : widget.difficulty.rounds(widget.method);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_timed) {
      _restore();
    } else {
      _start();
    }
  }

  Future<void> _restore() async {
    try {
      _prefs = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 2),
      );
      final saved = jsonDecode(
        _prefs!.getString(_progressKey) ?? '{}',
      ) as Map<String, dynamic>;
      _progress = saved;
      final step = saved[_token];
      if (step is int && step > 0 && step < _rounds) _step = step;
    } catch (_) {
      // An unavailable preferences store must never lock someone out.
    }
    if (mounted) setState(_start);
  }

  Future<void> _persist() async {
    _progress.remove(_token);
    if (!_done) _progress[_token] = _step;
    while (_progress.length > 16) {
      _progress.remove(_progress.keys.first);
    }
    try {
      await _prefs?.setString(_progressKey, jsonEncode(_progress));
    } catch (_) {
      // Continue this session offline even when local storage is full.
    }
  }

  void _start() {
    _ready = true;
    _entry = '';
    _wrong = _accepted = _holding = _memorize = false;
    _remaining = _interval;
    switch (widget.method) {
      case 'codes':
        final previous = _answer;
        do {
          _answer = (100 + _random.nextInt(900)).toString();
        } while (_answer == previous);
        _prompt = _answer;
      case 'math':
        final problem = _timed
            ? _deck.escape(_step)
            : _deck.next(widget.difficulty);
        _answer = problem.answer.toString();
        _prompt = problem.prompt;
      case 'memory':
        _answer = List.generate(5 + _step, (_) => _random.nextInt(10)).join();
        _prompt = _answer;
        _memorize = true;
        _reveal = Timer(const Duration(seconds: 5), _hideCode);
      case 'taps':
        if (!_timed) {
          _tiles.shuffle(_random);
          final previous = _target;
          do {
            _target = 1 + _random.nextInt(9);
          } while (_target == previous);
        }
      case 'holds':
        break;
    }
    if (!_hold && _interval > 0) _wait();
  }

  void _hideCode() {
    _reveal?.cancel();
    setState(() => _memorize = false);
  }

  // A relative timer per stage prevents wall clock changes or a long pause
  // from unlocking several prompts at once. Only finished stages persist.
  void _wait() {
    _pace?.cancel();
    _pace = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _remaining = max(0, _interval - timer.tick));
      if (_remaining == 0) {
        timer.cancel();
        if (_hold) HapticFeedback.mediumImpact();
        if (_accepted) _advance();
      }
    });
  }

  void _advance() {
    if (_done) return;
    _pace?.cancel();
    _step++;
    _done = _step >= _rounds;
    if (_timed) unawaited(_persist());
    HapticFeedback.selectionClick();
    if (_done) {
      setState(() {});
      widget.onComplete();
    } else {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      setState(_start);
    }
  }

  void _type(String digit) {
    if (_accepted || _done || _memorize) return;
    setState(() {
      _wrong = false;
      if (digit == 'delete') {
        if (_entry.isNotEmpty) _entry = _entry.substring(0, _entry.length - 1);
        return;
      }
      _entry += digit;
      if (_entry.length != _answer.length) return;
      if (_entry == _answer) {
        _accepted = true;
      } else {
        if (!_timed) _start();
        _wrong = true;
        _entry = '';
      }
    });
    if (_accepted && _remaining == 0) _advance();
  }

  void _tapNumber(int n) {
    if (_done || _remaining > 0) return;
    if (n == _target) {
      _advance();
    } else {
      setState(() {
        _start();
        _wrong = true;
      });
    }
  }

  void _beginHold([int? pointer]) {
    if (_holding || _done) return;
    _pointer = pointer;
    setState(() {
      _holding = true;
      _wrong = false;
      _remaining = _interval;
    });
    _wait();
  }

  void _release({bool cancelled = false}) {
    if (!_holding) return;
    _pointer = null;
    _pace?.cancel();
    if (!cancelled && _remaining == 0) {
      _advance();
    } else {
      setState(() {
        _holding = false;
        _wrong = true;
        _remaining = _interval;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _release(cancelled: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pace?.cancel();
    _reveal?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const Center(child: CircularProgressIndicator());
    if (_done) {
      return const Center(
        child: Icon(Icons.check_circle_outline_rounded, size: 64),
      );
    }
    final theme = Theme.of(context);
    final title = switch (widget.method) {
      'codes' => 'Copy the code',
      'memory' => _memorize ? 'Remember these digits' : 'Enter the digits',
      'math' => 'Solve the problem',
      'taps' when !_timed => 'Find the number',
      'holds' => 'Hold and release',
      _ => 'Confirm each prompt',
    };
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            children: [
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              if (_rounds > 1) ...[
                if (_rounds > 20)
                  LinearProgressIndicator(
                    value: _step / _rounds,
                    minHeight: 5,
                    borderRadius: BorderRadius.circular(5),
                  )
                else
                  Row(
                    children: [
                      for (int i = 0; i < _rounds; i++)
                        Expanded(
                          child: Container(
                            height: 5,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: i < _step
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                    ],
                  ),
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  child: Text('Step ${_step + 1} of $_rounds'),
                ),
              ],
              if (_hold || _taps) ...[
                const SizedBox(height: 24),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _remaining > 0
                        ? '$_remaining s'
                        : _hold
                        ? 'Release'
                        : _timed
                        ? 'Ready'
                        : 'Tap $_target',
                    style: theme.textTheme.displayMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 28),
                if (_taps && !_timed) ...[
                  if (_wrong) const Text('Missed it. Try a new target.'),
                  for (int row = 0; row < 3; row++)
                    Row(
                      children: [
                        for (final n in _tiles.skip(row * 3).take(3))
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: FilledButton.tonal(
                                onPressed: _remaining == 0
                                    ? () => _tapNumber(n)
                                    : null,
                                child: Text('$n'),
                              ),
                            ),
                          ),
                      ],
                    ),
                ] else if (_taps)
                  FilledButton.icon(
                    onPressed: _remaining == 0 ? _advance : null,
                    icon: const Icon(Icons.touch_app_rounded),
                    label: const Text('Confirm'),
                  )
                else ...[
                  Semantics(
                    button: true,
                    label: _holding ? 'Release' : 'Start holding',
                    onTap: () => _holding ? _release() : _beginHold(),
                    child: Listener(
                      onPointerDown: (e) => _beginHold(e.pointer),
                      onPointerUp: (e) {
                        if (e.pointer == _pointer) _release();
                      },
                      onPointerCancel: (e) {
                        if (e.pointer == _pointer) _release(cancelled: true);
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(
                          vertical: 28,
                          horizontal: 20,
                        ),
                        decoration: BoxDecoration(
                          color: _holding
                              ? theme.colorScheme.primary
                              : theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: ExcludeSemantics(
                          child: Text(
                            _holding
                                ? _remaining == 0
                                      ? 'Let go'
                                      : 'Keep holding'
                                : 'Hold for 5 seconds',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: _holding
                                  ? theme.colorScheme.onPrimary
                                  : theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_wrong)
                    const Text(
                      'Hold until the countdown ends. Try again.',
                      textAlign: TextAlign.center,
                    ),
                ],
              ] else ...[
                if (widget.method != 'memory' || _memorize)
                  Semantics(
                    liveRegion: true,
                    label: widget.method == 'math'
                        ? _prompt
                        : _prompt.split('').join(' '),
                    excludeSemantics: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _prompt,
                        style: theme.textTheme.displayLarge?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 3,
                        ),
                      ),
                    ),
                  ),
                if (_memorize && _wrong) const Text('Try this new sequence'),
                if (_memorize)
                  TextButton(
                    onPressed: _hideCode,
                    child: const Text('I’m ready'),
                  )
                else ...[
                  const SizedBox(height: 6),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _wrong
                          ? 'Try again'
                          : _accepted
                          ? 'Correct · $_remaining s'
                          : _entry
                                .padRight(_answer.length, '•')
                                .split('')
                                .join(' '),
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final row in const [
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9'],
                    ['', '0', 'delete'],
                  ])
                    Row(
                      children: [
                        for (final digit in row)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: digit.isEmpty
                                  ? const SizedBox.shrink()
                                  : FilledButton(
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(48, 54),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 9,
                                        ),
                                        backgroundColor:
                                            theme.colorScheme.surfaceContainer,
                                        foregroundColor:
                                            theme.colorScheme.onSurface,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            17,
                                          ),
                                        ),
                                      ),
                                      onPressed: _accepted
                                          ? null
                                          : () => _type(digit),
                                      child: digit == 'delete'
                                          ? const Icon(
                                              Icons.backspace_outlined,
                                              semanticLabel: 'Delete digit',
                                            )
                                          : Text(
                                              digit,
                                              style:
                                                  theme.textTheme.headlineSmall,
                                            ),
                                    ),
                            ),
                          ),
                      ],
                    ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
