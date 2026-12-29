import 'dart:convert';

import 'package:daybreak/alarm.dart';
import 'package:daybreak/clock.dart';
import 'package:daybreak/design.dart' show navy, peach;
import 'package:daybreak/main.dart';
import 'package:daybreak/protection.dart';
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
  Json? backup;
  String? openedSettings;
  String admin = 'absent';
  final adminCalls = <bool>[];
  bool recovered = false;
  final snoozed = <String, DateTime>{};
  bool fail = false;
  bool unavailable = false;
  Future<void> setupClock() async {
    SharedPreferences.setMockInitialValues({});
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    rules = {};
    backup = null;
    openedSettings = null;
    admin = 'absent';
    adminCalls.clear();
    recovered = false;
    snoozed.clear();
    active = [];
    fail = false;
    unavailable = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final m = Map<String, dynamic>.from(call.arguments as Map? ?? {});
          switch (call.method) {
            case 'status':
              if (unavailable) {
                throw PlatformException(code: 'offline');
              }
              return {
                'admin': admin,
                'recovered': recovered,
                'authorized': true,
                'notifications': true,
                'fullScreen': true,
                'audible': true,
                'scheduled': rules.keys.toList(),
                'active': active,
                'snoozed': snoozed.keys.toList(),
                'nextTimes': snoozed.map(
                  (id, at) => MapEntry(id, at.millisecondsSinceEpoch),
                ),
                'revisions': rules.map((id, a) => MapEntry(id, a['revision'])),
              };
            case 'settings':
              openedSettings = m['kind'];
              break;
            case 'setAdmin':
              adminCalls.add(m['enabled']);
              if (fail) throw PlatformException(code: 'no_activity');
              if (!m['enabled']) admin = 'off';
              break;
            case 'clockBackup':
              backup = m;
              break;
            case 'acknowledgeRecovery':
              recovered = false;
              break;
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
              active.first['muteUsed'] = true;
              active.first['quietUntil'] = DateTime.now()
                  .add(const Duration(minutes: 1))
                  .millisecondsSinceEpoch;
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

  test(
    'saved protection resists edits, cancellation and stale approvals',
    () async {
      await setupClock();
      clock.protectNew = true;
      await clock.save(clock.draft()..days = [1, 2]);
      clock.dispose();
      clock = Clock();
      await clock.start();
      final a = clock.alarms.single;
      expect(clock.draft().protected, isTrue);
      expect(a.guarded, isTrue);
      expect(rules[a.id]!['challenge'], isTrue);
      for (final edit in [
        a.copy()..protected = false,
        a.copy()..enabled = false,
        a.copy()..overrideAt = a.armed,
      ]) {
        await expectLater(clock.save(edit), throwsStateError);
      }
      await expectLater(clock.save(a, delete: true), throwsStateError);
      await clock.save(a.copy()..hour = 9, approvedRevision: a.revision);
      await expectLater(
        clock.save(a, approvedRevision: a.revision),
        throwsStateError,
      );
      expect(clock.alarms.single.hour, 9);
    },
  );

  test(
    'Clock rotates weekdays, rounds naps up and rejects wrong dates',
    () async {
      await setupClock();
      final weekly = ClockCopy.weekly(
        Alarm(hour: 23, minute: 58)..days = [1, 6, 7],
        5,
      );
      expect(weekly.days, [1, 2, 7]);
      expect(weekly.arguments, {
        'hour': 0,
        'minute': 3,
        'days': [2, 3, 1],
      });
      final now = DateTime(2026, 1, 4, 23, 30);
      final once = ClockCopy.once(DateTime(2026, 1, 4, 23, 58, 7), 5);
      expect(once.time, DateTime(2026, 1, 5, 0, 4));
      expect(once.canSend(now), isTrue);
      expect(once.canSend(once.time), isFalse);
      expect(ClockCopy.once(DateTime(2026, 1, 6, 7), 0).canSend(now), isFalse);
    },
  );
  Future<void> finishTaps(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(seconds: 3));
      await tap(t, find.text('Confirm'));
    }
  }

  testWidgets(
    'protected deletion can be cancelled or confirmed with a fresh task',
    (t) async {
      await setupClock();
      await clock.save(
        Alarm(label: 'Gym')
          ..protected = true
          ..escape = 'taps'
          ..escapeSeconds = 15,
      );
      await show(t, width: 320, height: 620);
      for (var i = 0; i < 2; i++) {
        await tap(t, find.byTooltip('Options for Gym'));
        await tap(t, find.text('Delete alarm'));
        expect(find.text('Delete Gym?'), findsOneWidget);
        if (i == 0) {
          await tap(t, find.text('Keep alarm unchanged'));
          expect(rules, hasLength(1));
        } else {
          await finishTaps(t);
          expect(rules, isEmpty);
        }
      }
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'sound editor saves the ramp and mute duration to native alarms',
    (t) async {
      await setupClock();
      await show(t);
      await tap(t, find.byTooltip('Add alarm'));
      await tap(t, find.text('Sound'));
      await tap(t, find.text('Gradual volume'));
      expect(find.text('One-time mute · 1 minute'), findsOneWidget);
      for (final (label, duration) in [
        ('Off', 'Off'),
        ('30s', '30 seconds'),
        ('1m', '1 minute'),
        ('2m', '2 minutes'),
      ]) {
        await tap(t, find.text(label));
        expect(find.text('One-time mute · $duration'), findsOneWidget);
        final segment = find
            .ancestor(of: find.text(label), matching: find.byType(Material))
            .first;
        expect(t.widget<Material>(segment).color, peach);
        final other = find
            .ancestor(
              of: find.text(label == '1m' ? '30s' : '1m'),
              matching: find.byType(Material),
            )
            .first;
        expect(t.widget<Material>(other).color, isNot(peach));
        expect(
          DefaultTextStyle.of(t.element(find.text(label))).style.color,
          navy,
        );
      }
      await tap(t, find.text('Done').last);
      await tap(t, find.text('Save alarm'));
      final rule = rules.values.single;
      expect(rule['volume'], 70);
      expect(rule['fadeStart'], 20);
      expect(rule['fade'], true);
      expect(rule['muteSeconds'], 120);
      expect(clock.alarms.single.copy().muteSeconds, 120);
      await tap(t, find.byTooltip('Options for Alarm'));
      await tap(t, find.text('Edit alarm'));
      await tap(t, find.text('Sound'));
      expect(find.text('One-time mute · 2 minutes'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('quick nap shows and schedules the selected mute length', (
    t,
  ) async {
    await setupClock();
    await show(t, width: 320, height: 620);
    await tap(t, find.text('Quick nap'));
    await tap(t, find.text('Volume & mute'));
    await tap(t, find.text('30s'));
    expect(find.text('One-time mute · 30 seconds'), findsOneWidget);
    await tap(t, find.text('Volume & mute'));
    await tap(t, find.text('Protect alarm'));
    await tap(t, find.textContaining('Nap 20 min'));
    expect(rules.values.single['muteSeconds'], 30);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('mute stays spent after expiry and reopening the firing', (
    t,
  ) async {
    await setupClock();
    final a = Alarm()..protected = true;
    await clock.save(a);
    active = [
      {'id': a.id, 'occurrence': 'wake', 'muteUsed': true, 'quietUntil': 1},
    ];
    await clock.refresh();
    await show(t);
    expect(find.textContaining('Mute '), findsNothing);
    expect(find.textContaining('Sound resumes'), findsNothing);
    expect(find.text('Start protection task'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'protected ringing has one timed mute and requires timed dismissal',
    (t) async {
      await setupClock();
      final a = Alarm()
        ..protected = true
        ..escape = 'taps'
        ..escapeSeconds = 15;
      await clock.save(a);
      active = [
        {'id': a.id, 'occurrence': 'wake'},
      ];
      await clock.refresh();
      await show(t);
      expect(find.text('Dismiss'), findsNothing);
      await tap(t, find.text('Start protection task'));
      await tap(t, find.text('Mute 1 min'));
      expect(active.single['muteUsed'], true);
      expect(find.text('Mute 1 min'), findsNothing);
      expect(find.textContaining('Sound resumes in'), findsOneWidget);
      await finishTaps(t);
      expect(active, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  test('snoozed alarms reject every change until finished', () async {
    await setupClock();
    final a = Alarm(label: 'Work')..days = [1, 2, 3, 4, 5, 6, 7];
    await clock.save(a);
    snoozed[a.id] = DateTime.now().add(const Duration(minutes: 5));
    await clock.refresh();
    final saved = clock.alarms.single;
    for (final edit in [
      saved.copy()..enabled = false,
      saved.copy()..hour = 9,
      saved.copy()..overrideAt = saved.armed,
    ]) {
      await expectLater(
        clock.save(edit, approvedRevision: saved.revision),
        throwsStateError,
      );
    }
    await expectLater(clock.save(saved, delete: true), throwsStateError);
    expect(rules[a.id]!['revision'], saved.revision);
    // A stale lock is rechecked with the phone instead of blocking forever.
    snoozed.clear();
    await clock.save(saved.copy()..enabled = false);
    expect(rules, isEmpty);
  });

  testWidgets('snoozed alarms and naps offer no way to edit or cancel', (
    t,
  ) async {
    await setupClock();
    final a = Alarm(label: 'Work')..days = [1, 2, 3, 4, 5, 6, 7];
    final nap = Alarm(label: 'Nap', kind: 'nap')
      ..armed = DateTime.now().add(const Duration(minutes: 20));
    await clock.save(a);
    await clock.save(nap);
    await show(t);
    // An editor left open underneath the ringing screen must not save either.
    await tap(t, find.text('Work · Every day'));
    expect(find.text('Edit alarm'), findsOneWidget);
    snoozed[a.id] = DateTime.now().add(const Duration(minutes: 5));
    snoozed[nap.id] = DateTime.now().add(const Duration(minutes: 6));
    await clock.refresh();
    await t.pumpAndSettle();
    final revision = rules[a.id]!['revision'];
    await tap(t, find.text('Save alarm'));
    expect(find.text(snoozedText), findsOneWidget);
    expect(find.text('Edit alarm'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();

    expect(find.byTooltip('Cancel Nap'), findsNothing);
    expect(find.text('Extend 5 minutes'), findsNothing);
    expect(find.textContaining('locked until finished'), findsOneWidget);
    expect(t.widget<Switch>(find.byType(Switch).first).onChanged, isNull);
    await tap(t, find.text('Work · Every day'));
    expect(find.text('Edit alarm'), findsNothing);
    await tap(t, find.byTooltip('Options for Work'));
    expect(find.text('Duplicate'), findsOneWidget);
    for (final label in [
      'Edit alarm',
      'Next occurrence only',
      'Delete alarm',
    ]) {
      expect(find.text(label), findsNothing);
    }
    expect(rules, hasLength(2));
    expect(rules[a.id]!['revision'], revision);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Clock handoff sends only regular time and repeat days, without changing Daybreak',
    (t) async {
      await setupClock();
      final a = Alarm(label: 'Private', hour: 7, minute: 20)..days = [1, 7];
      await clock.save(a);
      await show(t);
      await tap(t, find.byTooltip('Options for Private'));
      await tap(t, find.text('Separate Clock backup'));
      expect(backup, isNull);
      await tap(t, find.text('Set in Clock'));
      expect(backup, {
        'hour': 7,
        'minute': 25,
        'days': [2, 1],
      });
      expect(rules, hasLength(1));
      expect(clock.alarms.single.minute, 20);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('recovery notice reports confirmed alarms and can be cleared', (
    t,
  ) async {
    await setupClock();
    recovered = true;
    await clock.save(Alarm());
    await show(t);
    expect(
      find.textContaining('1 of 1 enabled alarms confirmed'),
      findsOneWidget,
    );
    await tap(t, find.byTooltip('Dismiss recovery notice'));
    expect(find.text('Daybreak was force-stopped'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Device Admin requires consent and follows system state even after cancellation',
    (t) async {
      await setupClock();
      await show(t, width: 320, height: 620);
      await tap(t, find.byTooltip('Alarm settings'));
      final setting = find.text('Uninstall protection');
      expect(setting, findsNothing);
      admin = 'off';
      await clock.refresh();
      await t.pumpAndSettle();
      await tap(t, setting);
      await tap(t, find.text('Keep off'));
      expect(adminCalls, isEmpty);
      await tap(t, setting);
      await tap(t, find.text('Continue to Android'));
      expect(adminCalls, [true]);
      expect(find.text('Device Admin is still off.'), findsOneWidget);
      await tap(t, find.text('Open security settings'));
      expect(openedSettings, 'security');
      expect(find.text('Check Force stop'), findsNothing);
      expect(find.textContaining('Device Admin active.'), findsNothing);
      admin = 'on';
      await clock.refresh();
      await t.pumpAndSettle();
      expect(find.text('Open security settings'), findsNothing);
      expect(find.textContaining('Device Admin active.'), findsOneWidget);
      await tap(t, find.text('Check Force stop'));
      expect(openedSettings, 'app');
      expect(adminCalls, [true]);
      await tap(t, setting);
      expect(adminCalls, [true, false]);
      expect(clock.status.admin, 'off');
      expect(find.text('Check Force stop'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('missing activation screen offers a retry without losing setup', (
    t,
  ) async {
    await setupClock();
    admin = 'off';
    await clock.refresh();
    await show(t);
    await tap(t, find.byTooltip('Alarm settings'));
    await tap(t, find.text('Uninstall protection'));
    fail = true;
    await tap(t, find.text('Continue to Android'));
    expect(
      find.text('Android couldn’t open the activation screen.'),
      findsOneWidget,
    );
    expect(find.text('Open security settings'), findsOneWidget);
    fail = false;
    await tap(t, find.text('Try again'));
    expect(adminCalls, [true, true]);
    expect(find.text('Device Admin is still off.'), findsOneWidget);
    await tap(t, find.text('Keep off'));
    expect(find.text('Try again'), findsNothing);
    expect(clock.status.admin, 'off');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('protected nap gets a native follow-up and a guarded extension', (
    t,
  ) async {
    await setupClock();
    await show(t);
    await tap(t, find.text('Quick nap'));
    await tap(t, find.text('Protect alarm'));
    await tap(t, find.text('Ring again after 5 minutes'));
    await tap(t, find.textContaining('Nap 20 min'));
    expect(rules.values.single['challenge'], true);
    expect(rules.values.single['backup'], true);
    await tap(t, find.text('Extend 5 minutes'));
    expect(find.text('Change Quick nap?'), findsOneWidget);
    await tap(t, find.text('Keep alarm unchanged'));
    expect(
      clock.alarms.single.armed!.difference(DateTime.now()).inMinutes,
      lessThanOrEqualTo(20),
    );
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'strong protection keeps the wake-up task and never requests admin',
    (t) async {
      await setupClock();
      admin = 'off';
      await clock.save(
        Alarm(label: 'Morning')
          ..steps = [
            ['memory'],
          ],
      );
      await show(t);
      await tap(t, find.byTooltip('Options for Morning'));
      await tap(t, find.text('Edit alarm'));
      await tap(t, find.text('Use strong protection'));
      await tap(t, find.text('Save alarm'));
      final a = clock.alarms.single;
      expect(a.guarded, true);
      expect(a.steps.single, ['memory']);
      expect(a.escapeSeconds, 60);
      expect(rules[a.id]!['backup'], true);
      expect(rules[a.id]!['snoozeLimit'], 0);
      expect(rules[a.id]!['quietSeconds'], 0);
      expect(adminCalls, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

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
      await tap(t, find.text('Difficulty · Hard'));
      await tap(t, find.text('Extreme'));
      expect(find.text('12 two-step problems'), findsOneWidget);
      await tap(t, find.text('Quiet for 60 sec'));
      await tap(t, find.text('Ring again after 5 minutes'));
      await tap(t, find.text('Emergency escape'));
      await tap(t, find.text('Timed holds'));
      await tap(t, find.text('2 min'));
      await tap(t, find.text('Try escape'));
      expect(find.text('Step 1 of 24'), findsOneWidget);
      await tap(t, find.byTooltip('Close practice'));
      await tap(t, find.text('5 min'));
      await tap(t, find.text('Done').last);
      expect(find.text('Timed holds · 5 min'), findsOneWidget);
      await tap(t, find.text('Done'));
      await tap(t, find.text('Save alarm'));
      final a = clock.alarms.single;
      expect(a.copy().difficulty.name, 'extreme');
      expect(
        Alarm.fromJson(a.json()..remove('difficulty')).difficulty.name,
        'hard',
      );
      expect(a.escape, 'holds');
      expect(a.copy().escapeSeconds, 300);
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

  test(
    'failed readback does not confirm an edited time from stale status',
    () async {
      await setupClock();
      final rule = Alarm(label: 'Work');
      await clock.save(rule);
      unavailable = true;
      await expectLater(clock.save(rule.copy()..hour = 8), throwsStateError);
      expect(clock.confirmed(clock.alarms.single), isFalse);
      expect(await clock.prefs.getString(Clock.journalKey), isNotNull);
      unavailable = false;
      await clock.refresh();
      expect(clock.alarms.single.hour, 8);
      expect(clock.confirmed(clock.alarms.single), isTrue);
    },
  );
  test('unreadable preferences still expose the native firing and never overwrite settings', () async {
    await setupClock();
    await clock.prefs.setString(Clock.storageKey, 'bad data');
    clock.dispose();
    active = [
      {'id': 'orphan', 'occurrence': 'alarm'},
    ];
    clock = Clock();
    await clock.start();
    expect(clock.status.active.single.id, 'orphan');
    expect(clock.problem, isNotNull);
    await expectLater(clock.preferences(), throwsStateError);
    await clock.action(clock.status.active.first, 'finish');
    expect(active, isEmpty);
    expect(await clock.prefs.getString(Clock.storageKey), 'bad data');
  });
  testWidgets('a failed dismissal can be retried after finishing an escape', (
    t,
  ) async {
    await setupClock();
    final rule = Alarm(label: 'Work')
      ..days = [1, 2, 3]
      ..steps = [
        ['memory'],
      ]
      ..escapeSeconds = 15;
    await clock.save(rule);
    active = [
      {'id': rule.id, 'occurrence': 'test'},
    ];
    await clock.refresh();
    await show(t);
    await tap(t, find.text('Emergency escape'));
    await tap(t, find.text('Mute 1 min'));
    expect(active.single['muteUsed'], true);
    expect(find.text('Mute 1 min'), findsNothing);
    expect(find.textContaining('Sound resumes in'), findsOneWidget);
    fail = true;
    for (var i = 0; i < 5; i++) {
      final code = t
          .widget<Text>(find.textContaining(RegExp(r'^[0-9]{3}$')))
          .data!;
      for (final digit in code.split('')) {
        await t.tap(find.text(digit));
        await t.pump();
      }
      await t.pump(const Duration(seconds: 3));
    }
    await t.pumpAndSettle();
    expect(find.text('Retry dismissal'), findsOneWidget);
    fail = false;
    await tap(t, find.text('Retry dismissal'));
    expect(active, isEmpty);
    expect(clock.alarms.single.enabled, isTrue);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('large text, compact screen and six repeat days remain usable', (
    t,
  ) async {
    await setupClock();
    t.platformDispatcher.textScaleFactorTestValue = 1.7;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await clock.save(
      Alarm(label: 'Office and school run')..days = [1, 2, 3, 4, 5, 6],
    );
    await show(t, width: 320, height: 620);
    await tap(t, find.textContaining('Office and school run'));
    expect(find.text('Edit alarm'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
