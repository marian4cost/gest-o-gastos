import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/finance.dart';

void main() {
  final ledger = <String, dynamic>{
    'cards': [
      {'id': 'principal', 'name': 'Principal', 'limit': 100000},
      {'id': 'reserva', 'name': 'Reserva', 'limit': 50000},
    ],
    'entries': [
      {
        'date': '2026-10-05',
        'description': 'Mercado',
        'category': 'Alimentação',
        'kind': 'expense',
        'status': 'settled',
        'amount': 4000,
      },
      {
        'date': '2026-11-05',
        'description': 'Mercado',
        'category': 'Alimentação',
        'kind': 'expense',
        'status': 'settled',
        'amount': 6000,
      },
      {
        'date': '2026-11-07',
        'description': 'Salário',
        'kind': 'income',
        'status': 'settled',
        'amount': 100000,
      },
      {
        'date': '2026-11-20',
        'description': 'Crédito esperado',
        'kind': 'income',
        'status': 'pending',
        'amount': 12000,
      },
    ],
    'purchases': [
      {
        'cardId': 'principal',
        'description': 'Curso',
        'category': 'Educação',
        'date': '2026-11-10',
        'firstMonth': '2026-11',
        'amount': 10001,
        'count': 3,
      },
      {
        'cardId': 'reserva',
        'description': 'Restaurante',
        'category': 'Alimentação',
        'date': '2026-11-11',
        'firstMonth': '2026-11',
        'amount': 2000,
        'count': 1,
      },
    ],
    'payments': [
      {
        'cardId': 'principal',
        'month': '2026-11',
        'date': '2026-11-15',
        'amount': 3000,
      },
    ],
  };

  test('separates income, spending and settlement across two cards', () {
    final month = monthSummary(ledger, '2026-11');
    expect(month.income, 112000);
    expect(month.cashIn, 100000);
    expect(month.expenses, 11334);
    expect(month.cashOut, 9000);
    expect(month.categories, {'Alimentação': 8000, 'Educação': 3334});
    final bills = statements(ledger).where((bill) => bill.month == '2026-11');
    expect(bills.map((bill) => bill.remaining), [334, 2000]);
  });

  test('computes monthly trend and commitments using local data', () {
    final result = insights(ledger, '2026-11');
    final ranked = result.where((item) => item.kind == 'category');
    expect(ranked.map((item) => item.category), ['Alimentação', 'Educação']);
    final trend = result.singleWhere((item) => item.kind == 'monthComparison');
    expect(trend.amount, 7334);
    expect(trend.changePercent, closeTo(1.8335, 0.00001));
    final future = result.singleWhere(
      (item) => item.kind == 'futureCommitment',
    );
    expect(future.amount, 6667);
  });

  test('suggests a category for recognizable spending descriptions', () {
    expect(categorize('RESTAURANTE EXEMPLO'), 'Alimentação');
    expect(categorize('UBER TRIP'), 'Transporte');
    expect(categorize('LOJA GENÉRICA 1234'), isNull);
  });
}
