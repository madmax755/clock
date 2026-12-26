// Run with TZ=America/New_York. January, March and November 2026 are in
// different offset conditions. Calendar fixtures mirror the Android JVM tests.
import 'package:daybreak/alarm.dart';

void main() {
  if (DateTime(2026, 1, 1).timeZoneOffset != const Duration(hours: -5)) {
    throw StateError('Run with TZ=America/New_York');
  }
  final cases = [
    (civil(DateTime(2026, 3, 8), 2, 30), DateTime.utc(2026, 3, 8, 7)),
    (civil(DateTime(2026, 11, 1), 1, 30), DateTime.utc(2026, 11, 1, 5, 30)),
    (
      (Alarm(
        hour: 1,
        minute: 30,
      )..days = [7]).next(DateTime.utc(2026, 11, 1, 5, 35).toLocal()),
      DateTime.utc(2026, 11, 8, 6, 30),
    ),
  ];
  for (final (actual, expected) in cases) {
    if (actual?.toUtc() != expected) {
      throw StateError('Expected $expected, got ${actual?.toUtc()}');
    }
  }
}
