import 'package:daybreak/challenges/challenges.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  int completions = 0;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    completions = 0;
  });

  Future<void> escape(
    WidgetTester t,
    String method, {
    int seconds = 15,
    String id = 'wake',
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EscapeTask(
            method: method,
            seconds: seconds,
            occurrence: id,
            onComplete: () => completions++,
          ),
        ),
      ),
    );
    await t.pump();
  }

  Future<void> enter(WidgetTester t, String text) async {
    for (final digit in text.split('')) {
      await t.tap(find.text(digit));
      await t.pump();
    }
  }

  testWidgets(
    'changing codes keep the same round on errors and enforce the full delay',
    (t) async {
      await escape(t, 'codes');
      await enter(t, '000');
      expect(find.text('Try again'), findsOneWidget);
      for (int i = 0; i < 5; i++) {
        final prompt = t
            .widget<Text>(find.textContaining(RegExp(r'^[0-9]{3}$')))
            .data!;
        await enter(t, prompt);
        await t.pump(const Duration(milliseconds: 2999));
        expect(find.text('Step ${i + 1} of 5'), findsOneWidget);
        expect(completions, 0);
        await t.pump(const Duration(milliseconds: 1));
      }
      expect(completions, 1);
    },
  );

  testWidgets(
    'holds need a release and an interrupted hold repeats only one round',
    (t) async {
      await escape(t, 'holds');
      final pos = t.getCenter(find.text('Hold for 5 seconds'));
      final hold = await t.startGesture(pos);
      await t.pump(const Duration(seconds: 15));
      expect(find.text('Release'), findsOneWidget);
      await hold.up();
      await t.pump();
      expect(find.text('Step 2 of 3'), findsOneWidget);
      final brief = await t.startGesture(pos);
      await t.pump(const Duration(seconds: 4));
      await brief.up();
      await t.pump();
      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(completions, 0);
    },
  );

  testWidgets(
    'completion persists only for the current occurrence after reopening',
    (t) async {
      await escape(t, 'taps', seconds: 60);
      await t.tap(find.text('Confirm'));
      await t.pump(const Duration(seconds: 3));
      expect(find.text('Step 1 of 20'), findsOneWidget);
      await t.tap(find.text('Confirm'));
      await t.pump();
      await escape(t, 'taps', seconds: 60, id: 'another');
      expect(find.text('Step 1 of 20'), findsOneWidget);
      await escape(t, 'taps', seconds: 60);
      expect(find.text('Step 2 of 20'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('timed math uses a separate minimum for every stage', (t) async {
    await escape(t, 'math');
    for (int i = 0; i < 3; i++) {
      final prompt = t.widget<Text>(find.textContaining(RegExp('[+×−]'))).data!;
      final [a, op, b] = prompt.split(' ');
      final value = switch (op) {
        '×' => int.parse(a) * int.parse(b),
        '−' => int.parse(a) - int.parse(b),
        '+' => int.parse(a) + int.parse(b),
        _ => throw StateError(prompt),
      };
      await enter(t, '$value');
      expect(completions, 0);
      await t.pump(const Duration(seconds: 5));
    }
    expect(completions, 1);
  });

  testWidgets('five-minute escape requires all 100 paced taps', (t) async {
    await escape(t, 'taps', seconds: 300);
    final confirm = find.widgetWithText(FilledButton, 'Confirm');
    for (var step = 1; step <= 100; step++) {
      await t.pump(const Duration(milliseconds: 2999));
      expect(find.text('Step $step of 100'), findsOneWidget);
      expect(t.widget<FilledButton>(confirm).onPressed, isNull);
      expect(completions, 0);
      await t.pump(const Duration(milliseconds: 1));
      await t.tap(confirm);
      await t.pump();
    }
    expect(completions, 1);
  });

  Future<void> play(WidgetTester t, String task) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChallengeTask(
            task: task,
            library: TargetLibrary(),
            onComplete: () => completions++,
          ),
        ),
      ),
    );
  }

  testWidgets(
    'memory grows over three rounds and shows a fresh code on error',
    (t) async {
      await play(t, 'memory');
      for (int length = 5; length <= 7; length++) {
        String code() => t
            .widget<Text>(find.textContaining(RegExp('^[0-9]{$length}\$')))
            .data!;
        if (length == 6) {
          final wrong = code().replaceRange(
            0,
            1,
            code().startsWith('0') ? '1' : '0',
          );
          await t.tap(find.text('I’m ready'));
          await t.pump();
          await enter(t, wrong);
          expect(find.text('Try this new sequence'), findsOneWidget);
          expect(find.text('Step 2 of 3'), findsOneWidget);
        }
        final prompt = code();
        expect(completions, 0);
        await t.pump(const Duration(seconds: 5));
        expect(find.text(prompt), findsNothing);
        await enter(t, prompt);
      }
      expect(completions, 1);
    },
  );

  testWidgets('math requires eight mixed two-operation problems', (t) async {
    await play(t, 'math');
    final types = <String>{};
    for (int i = 0; i < 8; i++) {
      expect(completions, 0);
      expect(find.text('Step ${i + 1} of 8'), findsOneWidget);
      final prompt = t.widget<Text>(find.textContaining(RegExp('[×÷]'))).data!;
      final [a, b, c] = RegExp('[0-9]+')
          .allMatches(prompt)
          .map((m) => int.parse(m[0]!))
          .toList();
      final ops = prompt.replaceAll(RegExp('[^×÷+−]'), '');
      types.add(ops);
      final answer = switch (ops) {
        '×+' => a * b + c,
        '÷+' => a ~/ b + c,
        '+×' => (a + b) * c,
        '−×' => a - b * c,
        _ => throw StateError(prompt),
      };
      if (ops == '÷+') expect(a % b, 0);
      await enter(t, '$answer');
    }
    expect(types, hasLength(4));
    expect(completions, 1);
  });

  testWidgets('ten paced targets reject early and incorrect taps', (t) async {
    await play(t, 'taps');
    for (int i = 0; i < 10; i++) {
      await t.tap(find.text('1'));
      await t.pump(const Duration(seconds: 2));
      String target() =>
          t.widget<Text>(find.textContaining('Tap ')).data!.split(' ').last;
      if (i == 1) {
        await enter(t, target() == '1' ? '2' : '1');
        expect(find.text('Missed it. Try a new target.'), findsOneWidget);
        await t.pump(const Duration(seconds: 2));
      }
      expect(find.text('Step ${i + 1} of 10'), findsOneWidget);
      await enter(t, target());
    }
    expect(completions, 1);
  });
}
