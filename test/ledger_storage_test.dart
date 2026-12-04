import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/local_backup.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The in-memory platform is the package's supported test double for the
// SharedPreferencesAsync API used by LedgerHome.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _storageKey = 'gastos.ledger.v2';
const _backupChannel = MethodChannel('gastos/backup');

Map<String, dynamic> _legacyLedger() => {
  'cards': [
    {
      'id': 'legacy-card',
      'name': 'Cartão antigo',
      'limit': 0,
      'closingDay': 20,
      'dueDay': 5,
    },
  ],
  'entries': [
    {
      'id': 'legacy-income',
      'kind': 'income',
      'date': '2026-11-01',
      'description': 'Salário',
      'amount': 250000,
      'type': 'Fixa',
      'method': 'Pix',
      'party': 'Empresa',
      'category': '',
      'status': 'settled',
      'recurring': true,
      'overrides': {
        '2026-12': {'status': 'pending'},
      },
    },
    {
      'id': 'legacy-expense',
      'kind': 'expense',
      'date': '2026-11-03',
      'description': 'Mercado',
      'amount': 12450,
      'type': 'Variável',
      'method': 'Débito',
      'party': '',
      'category': 'Alimentação',
      'status': 'pending',
      'recurring': false,
      'overrides': null,
    },
  ],
  'purchases': [
    {
      'id': 'legacy-purchase',
      'cardId': 'legacy-card',
      'date': '2026-11-12',
      'description': 'Fone',
      'category': 'Eletrônicos',
      'amount': 10001,
      'count': 3,
      'firstMonth': '2026-12',
    },
  ],
  'payments': [
    {
      'id': 'legacy-payment',
      'cardId': 'legacy-card',
      'month': '2026-12',
      'date': '2026-12-05',
      'amount': 3334,
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_backupChannel, null);
  });

  test('loads and saves the legacy gastos.ledger.v2 fixture intact', () async {
    final original = _legacyLedger();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          _storageKey: jsonEncode(original),
        });
    final preferences = SharedPreferencesAsync();

    final saved = await preferences.getString(_storageKey);
    final loaded = jsonDecode(saved!) as Map<String, dynamic>;
    for (final key in ['cards', 'entries', 'purchases', 'payments']) {
      expect(loaded[key], hasLength(original[key].length));
      expect(
        (loaded[key] as List)
            .cast<Map<String, dynamic>>()
            .every((record) => record['id'] is String),
        isTrue,
      );
    }
    final oldIncome = (loaded['entries'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere((item) => item['id'] == 'legacy-income');
    expect(oldIncome['recurring'], isTrue);
    expect(oldIncome['overrides']['2026-12']['status'], 'pending');
    expect((loaded['entries'] as List).last['category'], 'Alimentação');

    await preferences.setString(_storageKey, jsonEncode(loaded));
    final roundTrip =
        jsonDecode((await preferences.getString(_storageKey))!)
            as Map<String, dynamic>;
    expect(roundTrip, original);
  });

  test('LocalBackup accepts and preserves the legacy ledger schema', () async {
    final original = _legacyLedger();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_backupChannel, (call) async {
          expect(call.method, 'importLedger');
          return jsonEncode({
            'format': 'gestao-gastos-backup',
            'version': 1,
            'ledger': original,
          });
        });

    final imported = await LocalBackup.importLedger();
    expect(imported, original);
    expect(
      ((imported!['entries'] as List).first
          as Map)['overrides']['2026-12']['status'],
      'pending',
    );
    expect((imported['cards'] as List).first['limit'], 0);
  });
}
