import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/app_preferences.dart';
import 'package:gestao_gastos/design_system.dart';
import 'package:gestao_gastos/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _ledgerKey = 'gastos.ledger.v2';
const _preferencesKey = AppPreferences.storageKey;
const _updates = MethodChannel('gastos/updates');
const _profile = MethodChannel('gastos/profile');

Map<String, Object?> _entry({
  required String id,
  required String description,
  required String kind,
  required int amount,
  String accountGroup = 'general',
}) => {
  'id': id,
  'kind': kind,
  'date': DateTime.now().toIso8601String().substring(0, 10),
  'description': description,
  'amount': amount,
  'type': 'Variável',
  'method': 'Pix',
  'party': '',
  'category': 'Outros',
  'status': 'settled',
  'recurring': false,
  'accountGroup': accountGroup,
  'overrides': null,
};

Map<String, Object?> _ledger(List<Map<String, Object?>> entries) => {
  'entries': entries,
  'cards': <Object?>[],
  'purchases': <Object?>[],
  'payments': <Object?>[],
};

Future<SharedPreferencesAsync> _start(
  WidgetTester tester, {
  required Map<String, Object?> ledger,
  bool hideAmounts = false,
}) async {
  await tester.binding.setSurfaceSize(const Size(430, 980));
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  final storage = SharedPreferencesAsync();
  await storage.setString(_ledgerKey, jsonEncode(ledger));
  if (hideAmounts) {
    await storage.setString(_preferencesKey, jsonEncode({'hideAmounts': true}));
  }
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_updates, (_) async => null);
  messenger.setMockMethodCallHandler(
    _profile,
    (call) async => call.method == 'appVersion' ? '3.0.0' : null,
  );
  await tester.pumpWidget(const ExpensesApp());
  await tester.pumpAndSettle();
  return storage;
}

Future<void> _open(WidgetTester tester, String page) async {
  await tester.tap(
    find.descendant(of: find.byType(NeoNavigation), matching: find.text(page)),
  );
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_updates, null);
    messenger.setMockMethodCallHandler(_profile, null);
  });

  testWidgets(
    'profile full name reclassifies old own transfers without rewriting data',
    (tester) async {
      final ledger = _ledger([
        _entry(
          id: 'own-existing',
          description: 'Pix enviado Maria Pessoa Fictícia - Banco fictício',
          kind: 'expense',
          amount: 100001,
        ),
      ]);
      final storage = await _start(tester, ledger: ledger);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final before = await storage.getString(_ledgerKey);
      expect(find.textContaining('1.000,01'), findsWidgets);
      await AppPreferences.instance.update(name: 'Maria Pessoa Fictícia');
      await tester.pumpAndSettle();
      expect(find.textContaining('1.000,01'), findsNothing);
      expect(await storage.getString(_ledgerKey), before);
      await AppPreferences.instance.update(name: 'Maria');
      await tester.pumpAndSettle();
      expect(find.textContaining('1.000,01'), findsWidgets);
      expect(await storage.getString(_ledgerKey), before);
    },
  );

  testWidgets('privacy masks home and activity amounts after saved setting', (
    tester,
  ) async {
    final ledger = _ledger([
      _entry(
        id: 'private-income',
        description: 'Salário confidencial',
        kind: 'income',
        amount: 123456,
      ),
    ]);
    final storage = await _start(tester, ledger: ledger, hideAmounts: true);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    expect(find.textContaining('••••'), findsWidgets);
    expect(find.textContaining('1.234,56'), findsNothing);
    await _open(tester, 'Atividades');
    expect(find.text('Salário confidencial'), findsOneWidget);
    expect(find.textContaining('••••'), findsWidgets);
    expect(find.textContaining('1.234,56'), findsNothing);
    expect(jsonDecode((await storage.getString(_ledgerKey))!), ledger);
  });

  testWidgets(
    'preferences persist through an isolated store without changing the ledger',
    (tester) async {
      final ledger = _ledger([
        _entry(
          id: 'profile-ledger',
          description: 'Registro preservado',
          kind: 'income',
          amount: 98765,
        ),
      ]);
      final storage = await _start(tester, ledger: ledger);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final originalLedger = await storage.getString(_ledgerKey);

      final savedProfile = AppPreferences(storage: storage);
      await savedProfile.load();
      await savedProfile.update(
        name: 'Mariana QA',
        avatar: 1,
        themeMode: ThemeMode.light,
      );

      final savedPreferences =
          jsonDecode((await storage.getString(_preferencesKey))!)
              as Map<String, dynamic>;
      expect(savedPreferences['name'], 'Mariana QA');
      expect(savedPreferences['avatar'], 1);
      expect(savedPreferences['themeMode'], 'light');
      expect(await storage.getString(_ledgerKey), originalLedger);
    },
  );

  testWidgets('invalid local ledger still offers local restore', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(430, 980));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    await SharedPreferencesAsync().setString(_ledgerKey, '{malformed');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_updates, (_) async => null);
    messenger.setMockMethodCallHandler(
      _profile,
      (call) async => call.method == 'appVersion' ? '3.0.0' : null,
    );

    await tester.pumpWidget(const ExpensesApp());
    await tester.pumpAndSettle();

    expect(
      find.text('Não foi possível abrir os dados salvos.'),
      findsOneWidget,
    );
    expect(find.text('Restaurar cópia').hitTestable(), findsOneWidget);
  });

  testWidgets('cash entry is saved and reserve replaces portfolio navigation', (
    tester,
  ) async {
    final storage = await _start(
      tester,
      ledger: _ledger([
        _entry(
          id: 'general-expense',
          description: 'Conta geral QA',
          kind: 'expense',
          amount: 500,
        ),
        _entry(
          id: 'investment-income',
          description: 'Resgate da Caixinha QA',
          kind: 'income',
          amount: 2500,
          accountGroup: 'investment',
        ),
      ]),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final cashAction = find.text('Dinheiro físico');
    expect(cashAction, findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -1400));
    await tester.pumpAndSettle();
    expect(cashAction.hitTestable(), findsOneWidget);
    await tester.tap(cashAction.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar entrada'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'Venda em dinheiro',
    );
    await tester.enterText(find.byType(TextFormField).at(1), '45,50');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    var saved = jsonDecode((await storage.getString(_ledgerKey))!) as Map;
    final newEntry = (saved['entries'] as List).cast<Map>().singleWhere(
      (entry) => entry['description'] == 'Venda em dinheiro',
    );
    expect(newEntry['kind'], 'income');
    expect(newEntry['amount'], 4550);
    expect(newEntry['method'], 'Dinheiro');

    await _open(tester, 'Gastos');
    await tester.drag(
      find.widgetWithText(ChoiceChip, 'Cartão'),
      const Offset(-260, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Reserva').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Resgate da Caixinha QA'), findsOneWidget);
    expect(find.text('Conta geral QA'), findsNothing);
    expect(find.text('Reserva de emergência'), findsOneWidget);
    expect(find.text('Investimentos'), findsNothing);
    expect(find.text('Carteira'), findsNothing);
    expect(find.text('Notas'), findsNothing);
    expect(find.text('Importar prints'), findsNothing);
    saved = jsonDecode((await storage.getString(_ledgerKey))!) as Map;
    expect((saved['entries'] as List), hasLength(3));
  });
  testWidgets(
    'reserve editor saves locally and can return entry to monthly spending',
    (tester) async {
      final storage = await _start(tester, ledger: _ledger([]));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _open(tester, 'Gastos');
      await tester.drag(
        find.widgetWithText(ChoiceChip, 'Cartão'),
        const Offset(-260, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ChoiceChip, 'Reserva').hitTestable(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adicionar movimento'));
      await tester.pumpAndSettle();
      expect(find.text('Grupo de investimento'), findsNothing);
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'Reserva mensal fictícia',
      );
      await tester.enterText(find.byType(TextFormField).at(1), '100,00');
      await tester.scrollUntilVisible(
        find.text('Salvar'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      var saved = jsonDecode((await storage.getString(_ledgerKey))!) as Map;
      final entry = (saved['entries'] as List).single as Map;
      expect(entry['investmentGroup'], 'reserve');
      expect(entry['investmentKind'], 'contribution');
      expect(entry['investmentClassification'], 'manual');
      await tester.ensureVisible(find.text('Reserva mensal fictícia'));
      await tester.tap(find.text('Reserva mensal fictícia'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byType(DropdownButtonFormField<String>).first,
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contas gerais').last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Salvar'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      saved = jsonDecode((await storage.getString(_ledgerKey))!) as Map;
      expect((saved['entries'] as List).single['accountGroup'], 'general');
      await _open(tester, 'Gastos');
      expect(find.text('Reserva mensal fictícia'), findsNothing);
    },
  );
}
