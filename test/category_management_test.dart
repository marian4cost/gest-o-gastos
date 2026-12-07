import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/category_management.dart';
import 'package:gestao_gastos/finance.dart';

void main() {
  Map<String, dynamic> fixture() => {
    'metadata': {'custom': 'preserved'},
    'cards': [
      {'id': 'card', 'closingDay': 20, 'dueDay': 27},
    ],
    'entries': [
      {
        'id': 'e',
        'date': '2026-11-03',
        'kind': 'expense',
        'amount': 1000,
        'category': '',
      },
      {
        'id': 'r',
        'date': '2026-10-04',
        'kind': 'expense',
        'amount': 2000,
        'category': 'Outros',
        'recurring': true,
        'status': 'settled',
        'overrides': {
          '2026-11': {'amount': 2100, 'status': 'settled', 'memo': 'keep'},
        },
      },
    ],
    'purchases': [
      {
        'id': 'p',
        'cardId': 'card',
        'date': '2026-10-10',
        'firstMonth': '2026-10',
        'count': 3,
        'amount': 10001,
        'category': 'Outros',
      },
    ],
  };
  test('groups legacy uncategorized entries and the monthly installment', () {
    final expenses = categoryExpenses(fixture(), '2026-11');
    expect(expenses.length, 3);
    expect(expenses.map((e) => e.category), everyElement('Sem categoria'));
    expect(expenses.last.amount, 3334);
    expect(expenses.last.installment, '2/3');
  });
  test(
    'assigns single and multiple existing expenses without mutating amounts',
    () {
      final original = fixture();
      final expenses = categoryExpenses(original, '2026-11');
      final single = assignCategory(original, '2026-11', [
        expenses.first,
      ], 'Saúde');
      expect((single['entries'] as List).first['category'], 'Saúde');
      final next = assignCategory(single, '2026-11', expenses, 'Moradia');
      expect(
        categoryExpenses(next, '2026-11').map((e) => e.category),
        everyElement('Moradia'),
      );
      expect((original['entries'] as List).first['category'], '');
      expect((next['entries'] as List).first['amount'], 1000);
      expect(next['metadata'], original['metadata']);
      expect((next['purchases'] as List).first['amount'], 10001);
      expect(
        statements(next).map((b) => b.total),
        statements(original).map((b) => b.total),
      );
      expect(
        categoryExpenses(
          next,
          '2026-12',
        ).where((e) => e.installment != null).single.category,
        'Moradia',
      );
    },
  );
  test('creates persistent empty category and assigns selection to it', () {
    final original = fixture();
    final created = createCategory(original, '  Viagens  ');
    expect((created['categories'] as List).single['name'], 'Viagens');
    final next = assignCategory(
      created,
      '2026-11',
      categoryExpenses(created, '2026-11'),
      'Viagens',
    );
    expect(
      categoryExpenses(next, '2026-11').map((e) => e.category),
      everyElement('Viagens'),
    );
    expect(original.containsKey('categories'), false);
    expect(
      categoryNames(createCategory({'entries': []}, 'Artes')),
      contains('Artes'),
    );
  });
  test(
    'recurring category overrides preserve occurrence values and other months',
    () {
      final original = fixture();
      final item = categoryExpenses(
        original,
        '2026-11',
      ).firstWhere((e) => e.recurring);
      final next = assignCategory(original, '2026-11', [item], 'Educação');
      final source = (next['entries'] as List)[1];
      expect(source['category'], 'Outros');
      expect(source['overrides']['2026-11'], {
        'amount': 2100,
        'status': 'settled',
        'memo': 'keep',
        'category': 'Educação',
      });
      final entry = movements(
        next,
        '2026-11',
      ).firstWhere((e) => e['sourceId'] == 'r');
      expect(entry['date'], '2026-11-04');
      expect(entry['amount'], 2100);
      expect(
        movements(
          next,
          '2026-12',
        ).firstWhere((e) => e['sourceId'] == 'r')['category'],
        'Outros',
      );
    },
  );
  test('rejects blanks and duplicates ignoring accents and case', () {
    expect(() => createCategory({}, '  '), throwsArgumentError);
    expect(() => createCategory({}, ' SAUDE '), throwsArgumentError);
    final ledger = createCategory({}, 'Viágens');
    expect(() => createCategory(ledger, 'viagens'), throwsArgumentError);
    expect(() => createCategory({}, 'Outros'), throwsArgumentError);
  });
  test('excludes financial investments and reserves', () {
    final ledger = fixture();
    (ledger['entries'] as List).add({
      'id': 'i',
      'date': '2026-11-01',
      'kind': 'expense',
      'amount': 9000,
      'accountGroup': 'investment',
      'investmentGroup': 'reserve',
    });
    expect(categoryExpenses(ledger, '2026-11').length, 3);
  });
}
