import 'package:daybreak/challenges/challenges.dart';
import 'package:daybreak/challenges/scanner.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late TargetLibrary library;
  late List<String> alarms;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    library = TargetLibrary();
    alarms = [];
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ChallengeLibraryPage(
          library: library,
          linkedAlarms: (_) => alarms,
        ),
      ),
    );
    await tester.tap(find.text('Add a target'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Kitchen');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'no sensor required to share a card, nothing paired before verification',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await open(t);
      await t.tap(find.text('Make a printable QR card'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Scan to verify'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byType(QrImageView), findsOneWidget);
      expect(library.targets, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'two matching reads are required and linked alarms block removal',
    (t) async {
      await open(t);
      await t.tap(find.text('NFC sticker'));
      await t.pumpAndSettle();
      await t.tap(find.text('Read sticker'));
      await t.pumpAndSettle();
      final panel = t.widget<ScanPanel>(find.byType(ScanPanel));
      expect(panel.initialize, isFalse);
      expect(await panel.onRead('nfc:fixture'), isTrue);
      await t.pumpAndSettle();
      expect(library.targets, isEmpty);
      await t.tap(find.text('Scan to verify'));
      await t.pumpAndSettle();
      final second = t.widget<ScanPanel>(find.byType(ScanPanel));
      expect(await second.onRead('nfc:other'), isFalse);
      expect(library.targets, isEmpty);
      expect(await second.onRead('nfc:fixture'), isTrue);
      await t.pumpAndSettle();
      expect(library.targets.single.name, 'Kitchen');
      alarms.add('6 AM weekdays');
      await t.ensureVisible(find.byTooltip('Remove Kitchen'));
      await t.tap(find.byTooltip('Remove Kitchen'));
      await t.pumpAndSettle();
      expect(find.textContaining('6 AM weekdays'), findsOneWidget);
      expect(find.text('Remove'), findsNothing);
      await t.tap(find.text('Got it'));
      await t.pumpAndSettle();
      expect(library.targets, hasLength(1));
      alarms.clear();
      await t.tap(find.byTooltip('Remove Kitchen'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect(library.targets, isEmpty);
    },
  );
}
