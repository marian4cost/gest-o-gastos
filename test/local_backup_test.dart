import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/local_backup.dart';

const _channel = MethodChannel('gastos/backup');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  test('exports the validated ledger in a versioned JSON envelope', () async {
    String? saved;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          expect(call.method, 'exportLedger');
          saved = call.arguments as String;
          return true;
        });

    final ok = await LocalBackup.exportLedger({
      'cards': <dynamic>[],
      'entries': <dynamic>[],
      'purchases': <dynamic>[],
      'payments': <dynamic>[],
    });

    expect(ok, isTrue);
    final envelope = jsonDecode(saved!) as Map<String, dynamic>;
    expect(envelope['format'], 'gestao-gastos-backup');
    expect(envelope['version'], 1);
    expect(envelope['ledger']['purchases'], isEmpty);
  });

  test('rejects a backup with an orphaned purchase', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          _channel,
          (_) async => jsonEncode({
            'format': 'gestao-gastos-backup',
            'version': 1,
            'ledger': {
              'cards': [],
              'entries': [],
              'purchases': [
                {
                  'id': 'purchase-1',
                  'cardId': 'missing-card',
                  'date': '2026-12-01',
                  'description': 'Compra',
                  'amount': 1000,
                  'count': 1,
                  'firstMonth': '2026-12',
                },
              ],
              'payments': [],
            },
          }),
        );

    await expectLater(LocalBackup.importLedger(), throwsFormatException);
  });

  test('returns null when the user cancels restore', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (_) async => null);

    expect(await LocalBackup.importLedger(), isNull);
  });
}
