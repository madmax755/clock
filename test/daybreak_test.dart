import 'dart:convert';

import 'package:daybreak/alarm.dart';
import 'package:daybreak/clock.dart';
import 'package:daybreak/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Clock clock;
  late Map<String, Json> rules;
  late List<Json> active;
  bool fail = false;
  Future<void> setupClock() async {
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    rules = {};
    active = [];
    fail = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final m = Map<String, dynamic>.from(call.arguments as Map? ?? {});
          switch (call.method) {
            case 'status':
              return {
                'authorized': true,
                'notifications': true,
                'fullScreen': true,
                'audible': true,
                'scheduled': rules.keys.toList(),
                'active': active,
                'revisions': rules.map((id, a) => MapEntry(id, a['revision'])),
              };
            case 'schedule':
              if (fail) {
                throw PlatformException(
                  code: 'denied',
                  message: 'Scheduling denied',
                );
              }
              rules[m['id']] = m;
              break;
            case 'cancel':
              rules.remove(m['id']);
              break;
            case 'silence':
              active.first['silent'] = true;
              break;
            case 'finish':
              if (fail) {
                throw PlatformException(
                  code: 'error',
                  message: 'Try once more',
                );
              }
              active.removeWhere((e) => e['occurrence'] == m['occurrence']);
              break;
          }
          return null;
        });
    clock = Clock();
    await clock.start();
  }

  tearDown(() {
    clock.dispose();
  });

  test(
    'failed replacements and interrupted saves preserve the confirmed revision',
    () async {
      await setupClock();
      final a = Alarm(label: 'Work');
      await clock.save(a);
      fail = true;
      await expectLater(
        clock.save(a.copy()..label = 'Other'),
        throwsA(isA<PlatformException>()),
      );
      expect(clock.alarms.single.name, 'Work');
      expect(clock.confirmed(clock.alarms.single), isTrue);
      final recovered = a.copy()
        ..revision = 'r2'
        ..label = 'Recovered';
      await clock.prefs.setString(
        Clock.journalKey,
        jsonEncode({'rule': recovered.json(), 'delete': false}),
      );
      rules[a.id]!['revision'] = 'r2';
      await clock.refresh();
      expect(clock.alarms.single.name, 'Recovered');
      expect(await clock.prefs.getString(Clock.journalKey), isNull);
    },
  );

  Future<void> show(
    WidgetTester t, {
    double width = 390,
    double height = 844,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, height);
    addTearDown(t.view.reset);
    await t.pumpWidget(Daybreak(clock));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 8,
      );
    }
    await t.ensureVisible(finder.first);
    await t.pumpAndSettle();
    await t.tap(finder.first);
    await t.pumpAndSettle();
  }

  testWidgets(
    'empty state to saved alarm, duplicate, quick nap and cancellation',
    (t) async {
      await setupClock();
      await show(t);
      await tap(t, find.byTooltip('Add alarm'));
      await t.enterText(find.byType(TextField).first, 'Work');
      await tap(t, find.text('Save alarm'));
      expect(clock.alarms.single.name, 'Work');
      expect(find.text('NEXT ALARM'), findsOneWidget);
      await tap(t, find.byTooltip('Options for Work'));
      await tap(t, find.text('Duplicate'));
      await tap(t, find.text('Save alarm'));
      expect(rules, hasLength(2));
      await tap(t, find.text('Quick nap'));
      await tap(t, find.textContaining('Nap 20 min'));
      expect(clock.alarms.last.kind, 'nap');
      await tap(t, find.text('Extend 5 minutes'));
      final duration = clock.alarms.last.armed!.difference(DateTime.now());
      expect(duration.inMinutes, inInclusiveRange(24, 25));
      await tap(t, find.byTooltip('Cancel Quick nap'));
      expect(rules, hasLength(2));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'compact editor supports an equipment-free challenge and custom escape',
    (t) async {
      await setupClock();
      await show(t, width: 320, height: 620);
      await tap(t, find.byTooltip('Add alarm'));
      await tap(t, find.text('Wake-up challenge'));
      await tap(t, find.text('Mental math'));
      await tap(t, find.text('Quiet for 60 sec'));
      await tap(t, find.text('Ring again after 5 minutes'));
      await tap(t, find.text('Emergency escape'));
      await tap(t, find.text('Timed holds'));
      await tap(t, find.text('60 sec'));
      await tap(t, find.text('Done').last);
      await tap(t, find.text('Done'));
      await tap(t, find.text('Save alarm'));
      final a = clock.alarms.single;
      expect(a.escape, 'holds');
      expect(a.escapeSeconds, 60);
      expect(a.quietSeconds, 60);
      expect(a.backup, true);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'native active queue overrides editor and dismisses one firing at a time',
    (t) async {
      await setupClock();
      final a = Alarm(label: 'Work')..days = [1, 2, 3];
      await clock.save(a);
      await show(t);
      await tap(t, find.byTooltip('Add alarm'));
      active = [
        for (final id in ['first', 'second']) {'id': a.id, 'occurrence': id},
      ];
      await clock.refresh();
      await t.pumpAndSettle();
      await tap(t, find.text('Dismiss'));
      expect(active.single['occurrence'], 'second');
      await tap(t, find.text('Dismiss'));
      expect(active, isEmpty);
      expect(find.text('New alarm'), findsOneWidget);
      expect(clock.alarms.single.enabled, true);
      await t.pumpWidget(const SizedBox());
    },
  );
}
