import 'dart:convert';

import 'package:daybreak/alarm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('one-shot uses tomorrow after the selected minute and preserves explicit dates', () {
    final rule = Alarm(hour: 23, minute: 59);
    expect(
      rule.next(DateTime(2024, 2, 28, 23, 59)),
      DateTime(2024, 2, 29, 23, 59),
    );
    rule.date = DateTime(2024, 2, 27);
    expect(rule.next(DateTime(2024, 2, 28)), DateTime(2024, 2, 27, 23, 59));
  });
  test('skip, replacement and travel expire after just one occurrence', () {
    final rule = Alarm()..days = [1, 2, 3, 4, 5];
    final now = DateTime(2026, 12, 25, 22);
    final monday = DateTime(2026, 12, 28, 7);
    final tuesday = DateTime(2026, 12, 29, 7);
    expect(rule.next(now), monday);
    rule.overrideAt = monday;
    expect(rule.next(now), tuesday);
    rule.replacement = monday.subtract(const Duration(hours: 1));
    expect(rule.next(now), rule.replacement);
    expect(rule.next(rule.replacement!), tuesday);
    rule.replacement = monday.add(const Duration(hours: 1));
    expect(rule.next(monday), rule.replacement);
    rule.clearException();
    rule.steps = [
      ['math'],
    ];
    rule.travelAt = monday;
    expect(rule.registration(monday)['travel'], true);
    expect(rule.registration(tuesday)['travel'], false);
  });
  test('a skipped weekly alarm can be almost two weeks away', () {
    final a = Alarm()
      ..days = [1]
      ..overrideAt = DateTime(2027, 1, 4, 7);
    expect(a.next(DateTime(2026, 12, 28, 7)), DateTime(2027, 1, 11, 7));
  });
  test('only non-sensitive alarm fields reach the native scheduler', () {
    final rule = Alarm()
      ..steps = [
        ['target1', 'target2'],
        ['math'],
      ]
      ..backup = true
      ..escape = 'holds'
      ..days = [2, 4]
      ..travelAt = DateTime(2030);
    final copied = Alarm.fromJson(jsonDecode(jsonEncode(rule.json())));
    expect(copied.json(), rule.json());
    copied.steps[0].clear();
    expect(rule.steps.first, hasLength(2));
    expect(
      jsonEncode(rule.registration(DateTime(2030))),
      isNot(contains('target1')),
    );
    rule.steps.clear();
    expect(rule.registration(DateTime(2030))['backup'], isFalse);
  });
}
