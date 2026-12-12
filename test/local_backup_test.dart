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

  test(
    'local copy preserves own-transfer names and principal without analysis identity',
    () async {
      String? saved;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            if (call.method == 'exportLedger') {
              saved = call.arguments as String;
              return true;
            }
            return saved;
          });
      final ledger = <String, dynamic>{
        'cards': [
          {'id': 'c', 'name': 'Cartão fictício', 'limit': 0},
        ],
        'entries': [],
        'payments': [],
        'purchases': [
          {
            'id': 'p',
            'cardId': 'c',
            'date': '2026-11-01',
            'description': 'Transferência própria',
            'amount': 11000,
            'firstMonth': '2026-11',
            'count': 1,
            'ownTransfer': true,
            'transferPrincipal': 10000,
          },
        ],
        'ownTransferNames': ['Maria Pessoa Fictícia'],
        '_profileName': 'Identidade transitória',
      };
      await LocalBackup.exportLedger(ledger);
      final restored = await LocalBackup.importLedger();
      expect(restored!['ownTransferNames'], ['Maria Pessoa Fictícia']);
      expect(
        (restored['purchases'] as List).single['transferPrincipal'],
        10000,
      );
      expect(restored.containsKey('_profileName'), isFalse);
      expect(ledger.containsKey('_profileName'), isTrue);
    },
  );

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
