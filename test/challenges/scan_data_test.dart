import 'dart:convert';

import 'package:daybreak/challenges/challenges.dart';
import 'package:daybreak/challenges/scan_data.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:nfc_manager_ndef/nfc_manager_ndef.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sticker implements Ndef {
  _Sticker({this.message});
  NdefMessage? message;
  int writes = 0;
  String? firstError;
  @override
  bool isWritable = true;
  @override
  int maxSize = 512;
  @override
  NdefMessage? cachedMessage;
  @override
  Map<String, dynamic> get additionalData => {};
  @override
  Future<NdefMessage?> read() async {
    if (firstError case final String error) {
      firstError = null;
      throw PlatformException(code: error);
    }
    return message;
  }

  @override
  Future<void> write({required NdefMessage message}) async {
    writes++;
    this.message = message;
  }

  @override
  Future<void> writeLock() => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'UPC-A and equivalent EAN-13 match, unlike other formats or payloads',
    () {
      const product = '036000291452';
      final upc = normalizedCode(BarcodeFormat.upcA, product);
      expect(upc, normalizedCode(BarcodeFormat.ean13, '0$product'));
      expect(upc, isNot(normalizedCode(BarcodeFormat.ean13, '1$product')));
      expect(upc, isNot(normalizedCode(BarcodeFormat.code128, product)));
      expect(upc, isNot(normalizedCode(BarcodeFormat.qrCode, product)));
      expect(normalizedCode(BarcodeFormat.unknown, product), isNull);
      expect(normalizedCode(BarcodeFormat.qrCode, ''), isNull);
    },
  );

  test('Core NFC blank sticker error is distinct from read failures', () async {
    final blank = _Sticker()
      ..firstError = 'Error Domain=NFCError Code=403 "Zero length"';
    await readTag(blank, initialize: true);
    expect(blank.writes, 1);
    final lost = _Sticker()
      ..firstError = 'Error Domain=NFCError Code=100 "Not connected"';
    await expectLater(
      readTag(lost, initialize: true),
      throwsA(isA<PlatformException>()),
    );
    expect(lost.writes, 0);
  });

  test('a blank tag is written only with consent and read back', () async {
    final tag = _Sticker();
    await expectLater(
      readTag(tag, initialize: false),
      throwsA(isA<ScanIssue>()),
    );
    expect(tag.writes, 0);
    final result = await readTag(tag, initialize: true);
    expect(result, await readTag(tag, initialize: false));
    expect(tag.writes, 1);
  });

  test('do not write if a fresh read or cached snapshot has data', () async {
    final existing = NdefMessage(
      records: [
        NdefRecord(
          typeNameFormat: TypeNameFormat.unknown,
          identifier: Uint8List(0),
          type: Uint8List(0),
          payload: Uint8List.fromList([42]),
        ),
      ],
    );
    for (final sticker in [
      _Sticker(message: existing),
      _Sticker()..cachedMessage = existing,
      _Sticker()..maxSize = 1,
      _Sticker()..isWritable = false,
    ]) {
      await expectLater(
        readTag(sticker, initialize: true),
        throwsA(isA<ScanIssue>()),
      );
      expect(sticker.writes, 0);
    }
  });

  test(
    'the device key verifies a live scan without persisting its value',
    () async {
      final key = randomBytes(32);
      const code = 'qr:private-scan';
      expect(fingerprint(key, code), isNot(fingerprint(randomBytes(32), code)));
      SharedPreferences.setMockInitialValues({
        'daybreak.targets.v1': jsonEncode([
          {
            'name': 'Sink',
            'type': 'qr',
            'tested': 1,
            'digest': fingerprint(key, code),
            'id': 'sink',
          },
        ]),
      });
      FlutterSecureStorage.setMockInitialValues({
        'daybreak.scanKey.v1': base64Encode(key),
      });
      final library = TargetLibrary();
      await library.load();
      expect(library.storageError, isNull);
      final target = library.find('sink')!;
      expect(await library.verify(target, 'qr:another'), isFalse);
      expect(await library.verify(target, code), isTrue);
      expect(
        library.find('sink')!.lastTested.isAfter(target.lastTested),
        isTrue,
      );
      final saved = (await SharedPreferences.getInstance()).getString(
        'daybreak.targets.v1',
      )!;
      expect(saved.contains('private-scan'), isFalse);
      expect(saved.contains(base64Encode(key)), isFalse);
      FlutterSecureStorage.setMockInitialValues({});
      await library.load();
      expect(library.storageError, isNotNull);
      await expectLater(
        library.verify(library.find('sink')!, code),
        throwsA(isA<ScanIssue>()),
      );
    },
  );
}
