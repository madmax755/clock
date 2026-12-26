import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:ndef_record/ndef_record.dart';
import 'package:nfc_manager_ndef/nfc_manager_ndef.dart';

/// Canonicalize only the two representations of the same UPC. A Code 128
/// containing the same digits must still be a different target.
String? normalizedCode(BarcodeFormat format, String value) {
  if (value.isEmpty) return null;
  return switch (format) {
    BarcodeFormat.qrCode => 'qr:$value',
    BarcodeFormat.code128 => 'code128:$value',
    BarcodeFormat.ean8 => 'ean8:$value',
    BarcodeFormat.ean13 => 'ean13:$value',
    BarcodeFormat.upcA when value.length == 12 => 'ean13:0$value',
    _ => null,
  };
}

Uint8List randomBytes(int size) {
  final source = Random.secure();
  return Uint8List.fromList(List.generate(size, (_) => source.nextInt(256)));
}

String fingerprint(List<int> key, String value) =>
    Hmac(sha256, key).convert(utf8.encode(value)).toString();

class ScanIssue implements Exception {
  final String message;
  const ScanIssue(this.message);
}

bool _empty(NdefMessage? message) =>
    message == null ||
    message.records.isEmpty ||
    message.records.every(
      (r) =>
          r.typeNameFormat == TypeNameFormat.empty &&
          r.identifier.isEmpty &&
          r.type.isEmpty &&
          r.payload.isEmpty,
    );

/// A write requires explicit consent and a fresh read. Read errors must
/// propagate rather than being treated as evidence of an empty sticker.
Future<String> readTag(Ndef tag, {required bool initialize}) async {
  NdefMessage? message;
  try {
    message = await tag.read();
  } on PlatformException catch (error) {
    // Core NFC reports a blank sticker as a zero-length NDEF message
    // (403). nfc_manager's Pigeon layer serializes the NSError as code.
    if (!RegExp(r'^Error Domain=NFCError Code=403\b').hasMatch(error.code)) {
      rethrow;
    }
  }
  if (initialize) {
    if (!_empty(message) || !_empty(tag.cachedMessage)) {
      throw const ScanIssue(
        'This tag already contains data. Choose Read sticker to pair it without changing it.',
      );
    }
    final token = NdefMessage(
      records: [
        NdefRecord(
          typeNameFormat: TypeNameFormat.external,
          type: Uint8List.fromList(ascii.encode('daybreak:alarm')),
          identifier: Uint8List(0),
          payload: randomBytes(16),
        ),
      ],
    );
    if (!tag.isWritable || tag.maxSize < token.byteLength) {
      throw const ScanIssue(
        'Use a writable NDEF sticker with more free space.',
      );
    }
    await tag.write(message: token);
    message = await tag.read();
    if (message != token) {
      throw const ScanIssue(
        'Could not verify the write. Pair again using Read sticker.',
      );
    }
  }
  if (_empty(message)) {
    throw const ScanIssue(
      'Empty sticker. Choose Set up blank sticker when adding a new target.',
    );
  }
  return 'nfc:${base64Encode(message!.encode())}';
}
