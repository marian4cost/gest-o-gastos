import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/finance.dart';
import 'package:gestao_gastos/local_backup.dart';

const _channel = MethodChannel('gastos/backup');

Map<String, dynamic> _ledger() => {
  'cards': [
    {
      'id': 'card-test',
      'name': 'Cartão teste',
      'limit': 500000,
      'closingDay': 10,
      'dueDay': 18,
    },
  ],
  'entries': [
    {
      'id': 'entry-test',
      'kind': 'expense',
      'date': '2026-11-02',
      'amount': 4200,
      'description': 'Mercado teste',
      'category': 'Alimentação',
      'status': 'settled',
    },
    {
      'id': 'reserve-test',
      'kind': 'expense',
      'date': '2026-11-03',
      'amount': 15000,
      'description': 'Aporte reserva teste',
      'accountGroup': 'investment',
      'investmentGroup': 'reserve',
      'investmentKind': 'contribution',
      'category': 'Investimentos',
      'status': 'settled',
      'source': {'format': 'synthetic', 'row': 7},
      'recurring': true,
      'overrides': {
        '2026-12': {'amount': 17000, 'status': 'pending'},
      },
    },
  ],
  'purchases': [
    {
      'id': 'purchase-test',
      'cardId': 'card-test',
      'date': '2026-10-01',
      'firstMonth': '2026-10',
      'count': 3,
      'amount': 10001,
      'description': 'Compra teste',
      'category': 'Viagens',
    },
  ],
  'payments': [
    {
      'id': 'payment-test',
      'cardId': 'card-test',
      'month': '2026-11',
      'date': '2026-11-17',
      'amount': 3334,
    },
  ],
  'categories': [
    {'id': 'category-trip', 'name': 'Viagens'},
    {'id': 'category-empty', 'name': 'Presentes'},
  ],
  'investmentPositions': [
    {
      'id': 'position-test',
      'ticker': 'TEST11',
      'institution': 'Instituição teste',
    },
  ],
  'investmentNotes': [
    {
      'id': 'note-example',
      'institution': 'Instituição teste',
      'operationDate': '2026-11-03',
      'settlementDate': '2026-11-05',
      'settlementCents': -12450,
      'papers': ['TEST11'],
      'partial': true,
      'type': 'summary',
    },
    {
      'id': 'note-rental',
      'institution': 'Instituição teste',
      'operationDate': null,
      'settlementDate': '2026-11-08',
      'settlementCents': 0,
      'papers': ['TEST11'],
      'partial': false,
      'type': 'rental',
    },
  ],
  'investmentSnapshots': [
    {
      'id': 'snapshot-test',
      'positionId': 'position-test',
      'capturedAt': '2026-11-30',
      'quantityMicros': 12000000,
      'averagePriceCents': 10000,
      'costCents': 120000,
      'currentValueCents': 118800,
      'quoteCents': 9900,
      'resultCents': -1200,
    },
    {
      'id': 'snapshot-minimal',
      'positionId': 'position-test',
      'capturedAt': '2026-12-01',
    },
  ],
};

String _envelope(Map<String, dynamic> ledger) => jsonEncode({
  'format': 'gestao-gastos-backup',
  'version': 1,
  'ledger': ledger,
});

void _mockImport(Map<String, dynamic> ledger) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'importLedger');
        return _envelope(ledger);
      });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null),
  );

  test(
    'roundtrip preserves categories, positions, snapshots and reserve metadata without changing financial records',
    () async {
      final original = _ledger();
      final before = jsonEncode(original);
      String? exported;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_channel, (call) async {
            if (call.method == 'exportLedger') {
              exported = call.arguments as String;
              return true;
            }
            expect(call.method, 'importLedger');
            return exported;
          });
      expect(await LocalBackup.exportLedger(original), isTrue);
      final restored = (await LocalBackup.importLedger())!;
      expect(restored, original);
      expect(jsonEncode(original), before);
      expect(restored['categories'], original['categories']);
      expect(restored['investmentPositions'], original['investmentPositions']);
      expect(restored['investmentSnapshots'], original['investmentSnapshots']);
      expect((restored['entries'] as List)[1]['source'], {
        'format': 'synthetic',
        'row': 7,
      });
      expect((restored['entries'] as List)[1]['overrides'], {
        '2026-12': {'amount': 17000, 'status': 'pending'},
      });
      final beforeStatements = statements(original);
      final afterStatements = statements(restored);
      expect(
        afterStatements.map((s) => s.total),
        beforeStatements.map((s) => s.total),
      );
      expect(
        afterStatements.map((s) => s.paid),
        beforeStatements.map((s) => s.paid),
      );
      expect(
        afterStatements.map((s) => s.remaining),
        beforeStatements.map((s) => s.remaining),
      );
      for (final collection in ['entries', 'purchases', 'payments']) {
        expect(
          (restored[collection] as List).map((e) => [e['id'], e['amount']]),
          (original[collection] as List).map((e) => [e['id'], e['amount']]),
        );
      }
    },
  );

  test(
    'accepts version-1 backups from 3.0 without optional collections',
    () async {
      final legacy = _ledger()
        ..remove('categories')
        ..remove('investmentPositions')
        ..remove('investmentSnapshots');
      _mockImport(legacy);
      final restored = (await LocalBackup.importLedger())!;
      expect(restored, legacy);
      expect(restored.containsKey('investmentPositions'), isFalse);
      expect(restored.containsKey('investmentSnapshots'), isFalse);
      expect(restored.containsKey('categories'), isFalse);
    },
  );

  test(
    'rejects orphaned snapshot while leaving input financial values and IDs intact',
    () async {
      final ledger = _ledger();
      (ledger['investmentSnapshots'] as List).first['positionId'] =
          'missing-position';
      final before = jsonEncode(ledger);
      _mockImport(ledger);
      await expectLater(LocalBackup.importLedger(), throwsFormatException);
      expect(jsonEncode(ledger), before);
      await expectLater(
        LocalBackup.exportLedger(ledger),
        throwsFormatException,
      );
      expect(jsonEncode(ledger), before);
    },
  );

  for (final field in [
    'quantityMicros',
    'averagePriceCents',
    'costCents',
    'currentValueCents',
    'quoteCents',
  ]) {
    for (final invalid in [-1, 1.5]) {
      test(
        'rejects invalid $field=$invalid without modifying the payload',
        () async {
          final ledger = _ledger();
          (ledger['investmentSnapshots'] as List).first[field] = invalid;
          final before = jsonEncode(ledger);
          _mockImport(ledger);
          await expectLater(LocalBackup.importLedger(), throwsFormatException);
          expect(jsonEncode(ledger), before);
        },
      );
    }
  }

  test('rejects non-integer investment result', () async {
    final ledger = _ledger();
    (ledger['investmentSnapshots'] as List).first['resultCents'] = -1.5;
    _mockImport(ledger);
    await expectLater(LocalBackup.importLedger(), throwsFormatException);
  });
}
