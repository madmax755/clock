import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alarm.dart';
import 'challenges/challenges.dart';

const channel = MethodChannel('daybreak/alarms');

String errorText(Object e) => switch (e) {
  PlatformException(:final message) =>
    message ?? 'The phone could not schedule this alarm.',
  MissingPluginException() => 'Native alarms are unavailable on this device.',
  _ => e.toString().replaceFirst('Bad state: ', ''),
};

const snoozedText =
    'This alarm is snoozed. Finish it when it rings again before changing it.';

class Readiness {
  Readiness(Map m)
    : authorized = m['authorized'] == true,
      notifications = m['notifications'] == true,
      fullScreen = m['fullScreen'] == true,
      audible = m['audible'] == true,
      admin = m['admin'] ?? 'absent',
      recovered = m['recovered'] == true,
      warning = m['warning'],
      registered = Set<String>.from(m['scheduled'] ?? []),
      snoozed = Set<String>.from(m['snoozed'] ?? []),
      revisions = Map<String, String>.from(m['revisions'] ?? {}),
      next = {
        for (final e in (m['nextTimes'] as Map? ?? {}).entries)
          if (timestamp(e.value) != null) e.key as String: timestamp(e.value)!,
      },
      active = [for (final a in m['active'] ?? []) Firing(a)];
  final bool authorized, notifications, fullScreen, audible, recovered;
  final String admin;
  final String? warning;
  final Set<String> registered, snoozed;
  final Map<String, String> revisions;
  final Map<String, DateTime> next;
  final List<Firing> active;
}

class Clock extends ChangeNotifier {
  final library = TargetLibrary();
  final prefs = SharedPreferencesAsync();
  final List<Alarm> alarms = [];
  Readiness status = Readiness({});
  static const storageKey = 'daybreak.rules.1';
  static const journalKey = 'daybreak.journal.1';
  bool dim = false, protectNew = false;
  String defaultEscape = 'codes';
  int defaultSeconds = 30;
  String? problem, lastTest;
  bool _loaded = false;
  Future<void> _tail = Future.value();
  // Serialize platform callbacks with local commits, including reentrant
  // "changed" events sent before a native schedule call completes.
  Future<void> _serial(Future<void> Function() run) {
    final result = _tail.then((_) => run());
    _tail = result.catchError((Object _) {});
    return result;
  }

  Future<void> start() async {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') unawaited(refresh());
    });
    await Future.wait([library.load(), refresh()]);
  }

  Future<void> _persist() => prefs.setString(
    storageKey,
    jsonEncode({
      'alarms': [for (final a in alarms) a.json()],
      'escape': defaultEscape,
      'seconds': defaultSeconds,
      'dim': dim,
      'protectNew': protectNew,
      'lastTest': lastTest,
    }),
  );

  Future<void> preferences() => _serial(() async {
    if (!_loaded) throw StateError("Unlock your phone and retry.");
    await _persist();
    notifyListeners();
  });

  Future<void> refresh() => _serial(_refresh);
  Future<void> _refresh() async {
    try {
      // A storage failure must never hide an already ringing native alarm.
      status = Readiness((await channel.invokeMapMethod('status'))!);
      if (!_loaded) {
        final data =
            jsonDecode(await prefs.getString(storageKey) ?? '{}') as Json;
        final list = [for (final a in data['alarms'] ?? []) Alarm.fromJson(a)];
        alarms
          ..clear()
          ..addAll(list);
        defaultEscape = data['escape'] ?? 'codes';
        defaultSeconds = data['seconds'] ?? 30;
        dim = data['dim'] ?? false;
        protectNew = data['protectNew'] ?? false;
        lastTest = data['lastTest'];
        _loaded = true;
      }
      final journal = await prefs.getString(journalKey);
      var dirty = false;
      if (journal != null) {
        final pending = jsonDecode(journal) as Json;
        final a = Alarm.fromJson(pending['rule']);
        if (a.enabled
            ? status.revisions[a.id] == a.revision
            : !status.registered.contains(a.id)) {
          _replace(a, pending['delete']);
          dirty = true;
        }
      }
      final now = DateTime.now();
      for (final a in alarms.toList()) {
        if (!a.enabled ||
            a.repeating ||
            status.registered.contains(a.id) ||
            status.active.any((f) => f.id == a.id)) {
          continue;
        }
        if (a.armed != null && !a.armed!.isAfter(now)) {
          if (a.kind == 'alarm') {
            a.enabled = false;
          } else {
            alarms.remove(a);
          }
          dirty = true;
        }
      }
      if (dirty) await _persist();
      if (journal != null) await prefs.remove(journalKey);
      problem = null;
    } catch (e) {
      problem = errorText(e);
    }
    notifyListeners();
  }

  void _replace(Alarm a, bool delete) {
    final index = alarms.indexWhere((b) => b.id == a.id);
    if (index != -1) alarms.removeAt(index);
    if (!delete) alarms.insert(index < 0 ? alarms.length : index, a);
  }

  /// Snoozed and waiting to ring again. Changes stay blocked until finished.
  bool snoozed(String id) => status.snoozed.contains(id);
  Alarm? byId(String id) => alarms.where((a) => a.id == id).firstOrNull;
  List<String> linked(String target) => [
    for (final a in alarms)
      if (a.steps.any((s) => s.contains(target))) a.name,
  ];
  String taskName(String id) =>
      exercises[id] ?? library.find(id)?.name ?? 'Missing target';
  String stepsLabel(Alarm a) =>
      a.steps.map((s) => s.map(taskName).join(' or ')).join(' → ');
  Alarm draft() => Alarm()
    ..protected = protectNew
    ..escape = defaultEscape
    ..escapeSeconds = defaultSeconds;
  bool confirmed(Alarm a) =>
      problem == null &&
      a.enabled &&
      status.revisions[a.id] == a.revision &&
      status.registered.contains(a.id) &&
      status.authorized &&
      status.notifications;
  DateTime? time(Alarm a, DateTime now) {
    if (!confirmed(a)) return null;
    final next = status.next[a.id];
    if (next != null && !next.isBefore(now)) return next;
    return a.repeating ? a.next(now) : a.armed;
  }

  Future<void> save(
    Alarm draft, {
    bool delete = false,
    String? approvedRevision,
  }) => _serial(() async {
    if (!_loaded || problem != null) {
      await _refresh();
      if (problem != null) throw StateError(problem!);
    }
    if (snoozed(draft.id)) {
      // It may have rung or expired since the last status.
      await _refresh();
      if (snoozed(draft.id)) throw StateError(snoozedText);
    }
    // Validate the saved rule inside the queue. A draft can change its
    // protection or escape settings, and an alarm can fire mid-confirmation.
    final original = byId(draft.id);
    if (status.active.any((f) => f.id == draft.id)) {
      throw StateError('Finish the ringing alarm before changing it.');
    }
    if (original != null &&
        (original.guarded || approvedRevision != null) &&
        original.revision != approvedRevision) {
      throw StateError('Complete the protection task for this alarm first.');
    }
    final a = draft.copy()..revision = uuid.v4();
    if (delete) a.enabled = false;
    if (a.enabled) {
      if (a.steps
          .expand((s) => s)
          .any(
            (id) =>
                !exercises.containsKey(id) &&
                (library.storageError != null || library.find(id) == null),
          )) {
        throw StateError(
          'Pair a new target or change the challenge before saving.',
        );
      }
      if (!status.authorized || !status.notifications) {
        final granted = await channel.invokeMethod<bool>('request');
        await _refresh();
        if (granted != true || !status.authorized || !status.notifications) {
          throw StateError(
            'Allow alarms and notifications in Settings, then save again.',
          );
        }
      }
      final now = DateTime.now();
      a.armed = a.next(now);
      if (a.armed == null || !a.armed!.isAfter(now)) {
        throw StateError('Choose a time in the future.');
      }
    }
    await prefs.setString(
      journalKey,
      jsonEncode({'rule': a.json(), 'delete': delete}),
    );
    try {
      if (a.enabled) {
        await channel.invokeMethod('schedule', a.registration(a.armed!));
      } else {
        await channel.invokeMethod('cancel', {'id': a.id});
      }
    } catch (e) {
      await _refresh();
      rethrow;
    }
    // Only a matching native revision may commit a replacement.
    await _refresh();
    if (problem != null) throw StateError(problem!);
    if (!a.enabled && status.registered.contains(a.id)) {
      throw StateError('Could not confirm alarm cancellation.');
    }
    if (a.enabled && !confirmed(a) && !status.active.any((f) => f.id == a.id)) {
      throw StateError(
        problem ??
            'Alarm could not be confirmed. Check alarm access and retry.',
      );
    }
  });

  Future<void> action(Firing f, String action, {String? outcome}) => _serial(
    () async {
      await channel.invokeMethod(action, f.args);
      final a = byId(f.id);
      await _refresh();
      if (problem != null &&
          status.active.any((e) => e.occurrence == f.occurrence)) {
        throw StateError(problem!);
      }
      if (action == 'finish' && _loaded) {
        if (a?.kind == 'test') {
          lastTest = '$outcome · ${DateTime.now().toString().substring(0, 16)}';
        }
        await prefs.setString(
          'lastOutcome',
          jsonEncode({
            'when': DateTime.now().toIso8601String(),
            'action': outcome,
          }),
        );
        await prefs.remove('step.${f.occurrence}');
        // A stale dismissal after native snooze must not delete the rule.
        // _refresh removes only elapsed one-shots that have no registration.
        if (a?.kind == 'test') {
          await _persist();
          notifyListeners();
        }
      }
    },
  );
  @override
  void dispose() {
    channel.setMethodCallHandler(null);
    library.dispose();
    super.dispose();
  }
}
