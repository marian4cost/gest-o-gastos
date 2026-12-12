import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _storageKey = 'gastos.ledger.v2';
const _updateChannel = MethodChannel('gastos/updates');

String _dateInCurrentMonth() {
  final now = DateTime.now();
  return '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-05';
}

String _dateInPreviousMonth() {
  final previous = DateTime(DateTime.now().year, DateTime.now().month - 1, 5);
  return '${previous.year.toString().padLeft(4, '0')}-'
      '${previous.month.toString().padLeft(2, '0')}-05';
}

Map<String, dynamic> _entry(String id, String description) => {
  'id': id,
  'kind': 'expense',
  'date': _dateInCurrentMonth(),
  'description': description,
  'amount': 1299,
  'type': 'Variável',
  'method': 'Pix',
  'party': '',
  'category': 'Outros',
  'status': 'settled',
  'recurring': false,
  'overrides': null,
};

Map<String, dynamic> _card({String id = 'card-test', String? name}) => {
  'id': id,
  'name': name ?? 'Cartão de QA',
  'limit': 500000,
  'closingDay': 20,
  'dueDay': 28,
};

Map<String, dynamic> _ledger({
  List<Map<String, dynamic>>? entries,
  List<Map<String, dynamic>>? cards,
  List<Map<String, dynamic>>? purchases,
  List<Map<String, dynamic>>? payments,
}) => {
  'entries': entries ?? <Map<String, dynamic>>[],
  'cards': cards ?? <Map<String, dynamic>>[],
  'purchases': purchases ?? <Map<String, dynamic>>[],
  'payments': payments ?? <Map<String, dynamic>>[],
};

base class _FailingPreferences extends InMemorySharedPreferencesAsync {
  _FailingPreferences.withData(super.data) : super.withData();

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) {
    if (key == _storageKey) throw StateError('Falha de persistência simulada.');
    return super.setString(key, value, options);
  }
}

Future<void> _prepare(WidgetTester tester, Map<String, dynamic> ledger) async {
  await tester.binding.setSurfaceSize(const Size(480, 1000));
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.empty();
  await SharedPreferencesAsync().setString(_storageKey, jsonEncode(ledger));
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_updateChannel, (_) async => null);
  await tester.pumpWidget(const ExpensesApp());
  await tester.pumpAndSettle();
}

Future<void> _openPage(WidgetTester tester, String label) async {
  await tester.tap(find.bySemanticsLabel(label).last);
  await tester.pumpAndSettle();
}

Future<void> _openExpenses(WidgetTester tester, {bool cards = false}) async {
  await _openPage(tester, 'Gastos');
  await tester.tap(
    find.widgetWithText(ChoiceChip, cards ? 'Cartão' : 'Contas gerais'),
  );
  await tester.pumpAndSettle();
}

Future<void> _selectAll(WidgetTester tester, String page) async {
  if (page == 'Cartões') {
    await _openExpenses(tester, cards: true);
  } else {
    await _openExpenses(tester);
  }
  await tester.tap(find.text('Selecionar'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Selecionar tudo'));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_updateChannel, null);
  });

  testWidgets('cancelling expense deletion preserves its row and storage', (
    tester,
  ) async {
    await _prepare(
      tester,
      _ledger(
        entries: [
          _entry('entry-remove', 'Despesa de teste'),
          _entry('entry-keep', 'Outra despesa'),
        ],
      ),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _openExpenses(tester);
    await tester.tap(find.byTooltip('Excluir lançamento').first);
    await tester.pumpAndSettle();

    expect(find.text('Excluir lançamento?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    final saved =
        jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
            as Map<String, dynamic>;
    expect((saved['entries'] as List).map((row) => row['id']), [
      'entry-remove',
      'entry-keep',
    ]);
    expect(find.text('Despesa de teste'), findsOneWidget);
  });

  testWidgets('confirming expense deletion persists and preserves other rows', (
    tester,
  ) async {
    await _prepare(
      tester,
      _ledger(
        entries: [
          _entry('entry-remove', 'Despesa de teste'),
          _entry('entry-keep', 'Outra despesa'),
        ],
      ),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _openExpenses(tester);
    await tester.tap(find.byTooltip('Excluir lançamento').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    var saved =
        jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
            as Map<String, dynamic>;
    expect((saved['entries'] as List).map((row) => row['id']), ['entry-keep']);
    expect((saved['cards'] as List), isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const ExpensesApp());
    await tester.pumpAndSettle();
    await _openExpenses(tester);
    expect(find.text('Despesa de teste'), findsNothing);
    expect(find.text('Outra despesa'), findsOneWidget);

    saved =
        jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
            as Map<String, dynamic>;
    expect((saved['entries'] as List).map((row) => row['id']), ['entry-keep']);
  });

  testWidgets('deleting a recurring entry removes its future occurrences', (
    tester,
  ) async {
    final recurring = _entry('entry-monthly', 'Despesa mensal')
      ..['recurring'] = true;
    await _prepare(
      tester,
      _ledger(entries: [recurring, _entry('entry-keep', 'Outra despesa')]),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _openExpenses(tester);
    await tester.tap(find.byTooltip('Excluir lançamento').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('ocorrências mensais'), findsOneWidget);
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    final saved =
        jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
            as Map<String, dynamic>;
    expect((saved['entries'] as List).map((row) => row['id']), ['entry-keep']);
  });

  testWidgets('failed persistence keeps the visible row and saved snapshot', (
    tester,
  ) async {
    final original = _ledger(
      entries: [
        _entry('entry-remove', 'Despesa de teste'),
        _entry('entry-keep', 'Outra despesa'),
      ],
    );
    final originalSnapshot = jsonEncode(original);
    SharedPreferencesAsyncPlatform.instance = _FailingPreferences.withData({
      _storageKey: originalSnapshot,
    });
    await tester.binding.setSurfaceSize(const Size(480, 1000));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_updateChannel, (_) async => null);
    await tester.pumpWidget(const ExpensesApp());
    await tester.pumpAndSettle();
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _openExpenses(tester);
    await tester.tap(find.byTooltip('Excluir lançamento').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    expect(find.text('Despesa de teste'), findsOneWidget);
    expect(find.text('Não foi possível excluir o registro.'), findsOneWidget);
    expect(
      await SharedPreferencesAsync().getString(_storageKey),
      originalSnapshot,
    );
  });

  testWidgets('the existing edit form still confirms and deletes an entry', (
    tester,
  ) async {
    await _prepare(
      tester,
      _ledger(
        entries: [
          _entry('entry-remove', 'Despesa de teste'),
          _entry('entry-keep', 'Outra despesa'),
        ],
      ),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _openExpenses(tester);
    await tester.tap(find.text('Despesa de teste'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Remover registro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remover registro').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Remover registro?'), findsOneWidget);
    await tester.tap(find.text('Remover'));
    await tester.pumpAndSettle();

    final saved =
        jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
            as Map<String, dynamic>;
    expect((saved['entries'] as List).map((row) => row['id']), ['entry-keep']);
  });

  testWidgets('deleting an empty card persists and keeps other cards', (
    tester,
  ) async {
    await _prepare(
      tester,
      _ledger(
        cards: [
          _card(),
          {..._card(), 'id': 'other-card', 'name': 'Outro cartão'},
        ],
      ),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _openExpenses(tester, cards: true);
    await tester.tap(find.byTooltip('Excluir cartão').first);
    await tester.pumpAndSettle();
    expect(find.text('Excluir cartão?'), findsOneWidget);
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    final saved =
        jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
            as Map<String, dynamic>;
    expect((saved['cards'] as List).map((row) => row['id']), ['other-card']);
    expect((saved['entries'] as List), isEmpty);
    expect((saved['purchases'] as List), isEmpty);
    expect((saved['payments'] as List), isEmpty);
  });

  testWidgets('checkbox selection deletes only the checked entry', (
    tester,
  ) async {
    await _prepare(
      tester,
      _ledger(
        entries: [
          _entry('chosen', 'Despesa escolhida'),
          _entry('keep', 'Despesa preservada'),
        ],
      ),
    );
    await tester.binding.setSurfaceSize(const Size(360, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _openExpenses(tester);
    await tester.tap(find.text('Selecionar'));
    await tester.pumpAndSettle();
    final checkbox = find.descendant(
      of: find.widgetWithText(ListTile, 'Despesa escolhida'),
      matching: find.byType(Checkbox),
    );
    if (checkbox.hitTestable().evaluate().isEmpty) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -240));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(checkbox);
    expect(checkbox.hitTestable(), findsOneWidget);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    expect(find.text('1 selecionado(s)'), findsOneWidget);
    final clearSelection = find.text('Limpar seleção');
    await tester.drag(find.byType(ListView).last, const Offset(0, 240));
    await tester.pumpAndSettle();
    await tester.ensureVisible(clearSelection);
    expect(clearSelection.hitTestable(), findsOneWidget);
    await tester.tap(clearSelection.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('0 selecionado(s)'), findsOneWidget);
    await tester.ensureVisible(checkbox);
    await tester.tap(checkbox);
    await tester.pumpAndSettle();
    final deleteSelected = find.text('Excluir selecionados');
    await tester.drag(find.byType(ListView).last, const Offset(0, 240));
    await tester.pumpAndSettle();
    await tester.ensureVisible(deleteSelected);
    expect(deleteSelected.hitTestable(), findsOneWidget);
    await tester.tap(deleteSelected.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    final saved =
        jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
            as Map<String, dynamic>;
    expect((saved['entries'] as List).single['id'], 'keep');
    expect(find.text('Despesa preservada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('batch entry deletion affects visible month only and confirms', (
    tester,
  ) async {
    final entries = [
      _entry('entry-current-a', 'Despesa atual A'),
      _entry('entry-current-b', 'Despesa atual B'),
      {
        ..._entry('entry-previous', 'Despesa do mês anterior'),
        'date': _dateInPreviousMonth(),
      },
    ];
    await _prepare(tester, _ledger(entries: entries));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _selectAll(tester, 'Lançamentos');
    expect(find.text('Despesa do mês anterior'), findsNothing);
    await tester.tap(find.text('Excluir selecionados'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir lançamentos selecionados?'), findsOneWidget);

    await tester.tap(find.text('Excluir'));
    await tester.pumpAndSettle();

    final saved =
        jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
            as Map<String, dynamic>;
    expect((saved['entries'] as List).map((row) => row['id']), [
      'entry-previous',
    ]);
  });

  testWidgets('cancelling batch entry deletion leaves every record unchanged', (
    tester,
  ) async {
    final entries = [
      _entry('entry-current-a', 'Despesa atual A'),
      _entry('entry-current-b', 'Despesa atual B'),
      {
        ..._entry('entry-previous', 'Despesa do mês anterior'),
        'date': _dateInPreviousMonth(),
      },
    ];
    final snapshot = jsonEncode(_ledger(entries: entries));
    await _prepare(tester, _ledger(entries: entries));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _selectAll(tester, 'Lançamentos');
    await tester.tap(find.text('Excluir selecionados'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(await SharedPreferencesAsync().getString(_storageKey), snapshot);
    expect(find.text('Despesa atual A'), findsOneWidget);
    expect(find.text('Despesa atual B'), findsOneWidget);
  });

  testWidgets(
    'batch card selection excludes linked cards and can be cancelled',
    (tester) async {
      final cards = [
        _card(id: 'empty-a', name: 'Cartão vazio A'),
        _card(id: 'linked-purchase', name: 'Cartão com compra'),
        _card(id: 'linked-payment', name: 'Cartão com pagamento'),
        _card(id: 'empty-b', name: 'Cartão vazio B'),
      ];
      final ledger = _ledger(
        cards: cards,
        purchases: [
          {
            'id': 'purchase-linked',
            'cardId': 'linked-purchase',
            'date': _dateInCurrentMonth(),
            'description': 'Compra vinculada',
            'category': 'Outros',
            'amount': 1200,
            'count': 1,
            'firstMonth': _dateInCurrentMonth().substring(0, 7),
          },
        ],
        payments: [
          {
            'id': 'payment-linked',
            'cardId': 'linked-payment',
            'month': _dateInCurrentMonth().substring(0, 7),
            'date': _dateInCurrentMonth(),
            'amount': 500,
          },
        ],
      );
      final snapshot = jsonEncode(ledger);
      await _prepare(tester, ledger);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _selectAll(tester, 'Cartões');
      await tester.tap(find.text('Excluir selecionados'));
      await tester.pumpAndSettle();
      expect(find.text('Excluir cartões selecionados?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(await SharedPreferencesAsync().getString(_storageKey), snapshot);

      await tester.tap(find.text('Excluir selecionados'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir'));
      await tester.pumpAndSettle();

      final saved =
          jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
              as Map<String, dynamic>;
      expect((saved['cards'] as List).map((row) => row['id']), [
        'linked-purchase',
        'linked-payment',
      ]);
      expect((saved['purchases'] as List).single['id'], 'purchase-linked');
      expect((saved['payments'] as List).single['id'], 'payment-linked');
    },
  );

  for (final link in ['purchase', 'payment']) {
    testWidgets('a card with a linked $link cannot be deleted', (tester) async {
      final linkedItem = link == 'purchase'
          ? {
              'id': 'purchase-linked',
              'cardId': 'card-test',
              'date': _dateInCurrentMonth(),
              'description': 'Compra vinculada',
              'category': 'Outros',
              'amount': 1200,
              'count': 1,
              'firstMonth': _dateInCurrentMonth().substring(0, 7),
            }
          : {
              'id': 'payment-linked',
              'cardId': 'card-test',
              'month': _dateInCurrentMonth().substring(0, 7),
              'date': _dateInCurrentMonth(),
              'amount': 500,
            };
      await _prepare(
        tester,
        _ledger(
          cards: [_card()],
          purchases: link == 'purchase' ? [linkedItem] : null,
          payments: link == 'payment' ? [linkedItem] : null,
        ),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _openExpenses(tester, cards: true);
      await tester.tap(find.byTooltip('Excluir cartão'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('compra'), findsWidgets);
      expect(find.textContaining('pagamento'), findsWidgets);
      expect(find.text('Fechar'), findsOneWidget);
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();

      final saved =
          jsonDecode((await SharedPreferencesAsync().getString(_storageKey))!)
              as Map<String, dynamic>;
      expect((saved['cards'] as List).single['id'], 'card-test');
      expect(
        (saved['purchases'] as List),
        link == 'purchase' ? isNotEmpty : isEmpty,
      );
      expect(
        (saved['payments'] as List),
        link == 'payment' ? isNotEmpty : isEmpty,
      );
    });
  }
}
