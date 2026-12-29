import 'package:uuid/uuid.dart';

import 'challenges/exercises.dart';

typedef Json = Map<String, dynamic>;

const sounds = {
  'default': 'System alarm',
  'dawn': 'First light',
  'pulse': 'Pulse',
};
const exercises = {
  'math': 'Mental math',
  'memory': 'Memory sequence',
  'taps': 'Paced taps',
};
const escapes = {
  'codes': 'Copy codes',
  'holds': 'Timed holds',
  'math': 'Mental math',
  'taps': 'Paced taps',
};
const uuid = Uuid();

String escapeDurationLabel(int seconds) =>
    seconds > 60 && seconds % 60 == 0 ? '${seconds ~/ 60} min' : '$seconds sec';

DateTime? timestamp(Object? n) =>
    n is int ? DateTime.fromMillisecondsSinceEpoch(n) : null;

/// A civil time in the device's zone. Prefer the first repeated minute.
/// If the requested time falls in a forward gap, use the start of valid time.
DateTime civil(DateTime date, int hour, int minute) {
  final t = DateTime(date.year, date.month, date.day, hour, minute);
  final before = t.subtract(const Duration(hours: 5));
  final offset = t.timeZoneOffset - before.timeZoneOffset;
  if (offset.isNegative) {
    final earlier = t.add(offset);
    if (earlier.hour == hour &&
        earlier.minute == minute &&
        earlier.day == t.day) {
      return earlier;
    }
  }
  if (t.hour != hour || t.minute != minute) {
    var candidate = t;
    for (var i = 0; i < 180; i++) {
      final previous = candidate.subtract(const Duration(minutes: 1));
      if (previous.day != t.day ||
          previous.hour * 60 + previous.minute < hour * 60 + minute) {
        break;
      }
      candidate = previous;
    }
    return candidate;
  }
  return t;
}

class Alarm {
  Alarm({
    String? id,
    this.hour = 7,
    this.minute = 0,
    this.label = '',
    this.kind = 'alarm',
  }) : id = id ?? uuid.v4();
  String id, label, kind;
  String revision = '';
  int hour, minute;
  bool enabled = true;
  List<int> days = [];
  DateTime? date;
  // Absolute instants for an armed one-shot and a single-occurrence exception.
  DateTime? armed, overrideAt, replacement, travelAt;
  String sound = 'default',
      escape = 'codes',
      toneName = '',
      vibrationPattern = 'double';
  String get soundLabel =>
      sounds[sound] ?? (toneName.isEmpty ? 'Device alarm' : toneName);
  int volume = 70, fadeStart = 20, muteSeconds = 60;
  int snoozeMinutes = 5, snoozeLimit = 1, quietSeconds = 30, escapeSeconds = 30;
  bool protected = false, backup = false, fade = false, vibrate = true;
  Difficulty difficulty = Difficulty.hard;
  List<List<String>> steps = [];

  bool get repeating => days.isNotEmpty;
  bool get challenge => steps.isNotEmpty;
  bool get guarded => protected && enabled;
  bool get needsTask => challenge || protected;
  String get name => label.trim().isEmpty
      ? switch (kind) {
          'test' => 'Test alarm',
          'nap' => 'Quick nap',
          _ => 'Alarm',
        }
      : label.trim();
  Alarm copy() => Alarm.fromJson(json());

  void clearException() {
    overrideAt = null;
    replacement = null;
    travelAt = null;
  }

  DateTime? next(DateTime after, {bool ordinary = false}) {
    if (kind != 'alarm') return armed;
    if (!repeating && date != null) return civil(date!, hour, minute);
    if (!ordinary && replacement != null && replacement!.isAfter(after)) {
      return replacement;
    }
    for (int i = 0; i <= 14; i++) {
      final day = DateTime(after.year, after.month, after.day + i);
      if (repeating && !days.contains(day.weekday)) continue;
      final t = civil(day, hour, minute);
      if (t.isAfter(after) && (ordinary || t != overrideAt)) return t;
    }
    return null;
  }

  Json json() => {
    'id': id,
    'revision': revision,
    'hour': hour,
    'minute': minute,
    'label': label,
    'kind': kind,
    'enabled': enabled,
    'days': days,
    'date': date?.toIso8601String(),
    'toneName': toneName,
    'armed': armed?.millisecondsSinceEpoch,
    'overrideAt': overrideAt?.millisecondsSinceEpoch,
    'replacement': replacement?.millisecondsSinceEpoch,
    'travelAt': travelAt?.millisecondsSinceEpoch,
    'sound': sound,
    'vibrationPattern': vibrationPattern,
    'vibrate': vibrate,
    'fade': fade,
    'volume': volume,
    'fadeStart': fadeStart,
    'muteSeconds': muteSeconds,
    'snoozeMinutes': snoozeMinutes,
    'snoozeLimit': snoozeLimit,
    'difficulty': difficulty.name,
    'steps': steps,
    'quietSeconds': quietSeconds,
    'backup': backup,
    'protected': protected,
    'escape': escape,
    'escapeSeconds': escapeSeconds,
  };

  Json registration(DateTime when) => {
    'id': id,
    'revision': revision,
    'hour': hour,
    'minute': minute,
    'label': name,
    'kind': kind,
    'days': days,
    'next': when.millisecondsSinceEpoch,
    if (overrideAt != null) 'overrideAt': overrideAt!.millisecondsSinceEpoch,
    'travel': travelAt == when && challenge,
    'challenge': needsTask,
    'sound': sound,
    'vibrationPattern': vibrationPattern,
    'vibrate': vibrate,
    'fade': fade,
    'volume': volume,
    'fadeStart': fadeStart,
    'muteSeconds': muteSeconds,
    'snoozeMinutes': snoozeMinutes,
    'snoozeLimit': snoozeLimit,
    'quietSeconds': quietSeconds,
    'backup': needsTask && backup,
  };

  factory Alarm.fromJson(Json m) =>
      Alarm(
          id: m['id'],
          hour: m['hour'],
          minute: m['minute'],
          label: m['label'],
          kind: m['kind'],
        )
        ..revision = m['revision'] ?? ''
        ..enabled = m['enabled']
        ..days = List<int>.from(m['days'])
        ..date = DateTime.tryParse(m['date'] ?? '')
        ..armed = timestamp(m['armed'])
        ..overrideAt = timestamp(m['overrideAt'])
        ..replacement = timestamp(m['replacement'])
        ..travelAt = timestamp(m['travelAt'])
        ..sound = m['sound']
        ..toneName = m['toneName'] ?? ''
        ..vibrationPattern = m['vibrationPattern'] ?? 'double'
        ..vibrate = m['vibrate']
        ..fade = m['fade']
        ..volume = m['volume'] ?? 70
        ..fadeStart = m['fadeStart'] ?? 20
        ..muteSeconds = m['muteSeconds'] ?? 60
        ..snoozeMinutes = m['snoozeMinutes']
        ..snoozeLimit = m['snoozeLimit']
        ..difficulty =
            Difficulty.values
                .where((d) => d.name == m['difficulty'])
                .firstOrNull ??
            Difficulty.hard
        ..steps = [for (final row in m['steps']) List<String>.from(row)]
        ..quietSeconds = m['quietSeconds']
        ..backup = m['backup']
        ..protected = m['protected'] ?? false
        ..escape = m['escape']
        ..escapeSeconds = m['escapeSeconds'];
}

class Firing {
  Firing(Map m)
    : id = m['id'],
      occurrence = m['occurrence'],
      snoozes = m['snoozes'] ?? 0,
      quietUntil = timestamp(m['quietUntil']),
      muteUsed = m['muteUsed'] == true,
      silent = m['silent'] == true,
      travel = m['travel'] == true,
      backup = m['backup'] == true;
  final String id, occurrence;
  final int snoozes;
  final DateTime? quietUntil;
  final bool muteUsed, silent, travel, backup;
  Json get args => {'id': id, 'occurrence': occurrence};
}
