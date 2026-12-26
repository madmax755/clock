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
      final prompt = t.widget<Text>(find.textContaining(' + ')).data!;
      final sum = prompt.split(' + ').map(int.parse).reduce((a, b) => a + b);
      await enter(t, '$sum');
      expect(completions, 0);
      await t.pump(const Duration(seconds: 5));
    }
    expect(completions, 1);
  });

  testWidgets('a memory sequence is hidden before accepting input', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChallengeTask(
            task: 'memory',
            library: TargetLibrary(),
            onComplete: () => completions++,
          ),
        ),
      ),
    );
    final prompt = t
        .widget<Text>(find.textContaining(RegExp(r'^[0-9]{4}$')))
        .data!;
    expect(find.text('Delete digit'), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(find.text(prompt), findsNothing);
    await enter(t, prompt);
    expect(completions, 1);
  });
}
