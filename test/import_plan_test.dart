import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/import_plan.dart';
import 'package:gestao_gastos/sheet_reader.dart';

void main() {
  test('imports a single known installment as one logical purchase', () {
    final rows = [
      const SheetRow('Cartão de Crédito', 10, 'card', {
        'card': 'Cartão QA',
        'limit': '1.000,00',
      }),
      const SheetRow('Dezembro 2026', 12, 'purchase', {
        'card': 'Cartão QA',
        'date': '2026-11-12',
        'description': 'Compra exemplo',
        'category': 'Educação',
        'amount': '100,01',
        'partAmount': '33,34',
        'count': '3',
        'part': '1/3',
        'firstMonth': '2026-12',
      }),
      const SheetRow('Novembro 2026', 14, 'expense', {
        'date': '2026-11-30',
        'description': 'Pagamento fatura Cartão QA dezembro/2026',
        'method': 'Pix',
        'type': 'Despesa',
        'amount': '30,00',
        'status': 'settled',
      }),
    ];
    final plan = planImport(rows, {
      'cards': <dynamic>[],
      'entries': <dynamic>[],
      'purchases': <dynamic>[],
      'payments': <dynamic>[],
    });

    final purchase = plan.items.singleWhere((item) => item.kind == 'purchase');
    expect(purchase.selectable, isTrue);
    expect(purchase.record!['firstMonth'], '2026-12');
    expect(purchase.record!['amount'], 10001);
    expect(purchase.detail, contains('2/3 em 2027-01'));
    expect(plan.items.where((item) => item.kind == 'expense'), isEmpty);

    final payment = plan.items.singleWhere((item) => item.kind == 'payment');
    expect(payment.selectable, isTrue);
    expect(payment.record!['month'], '2026-12');
    final imported = plan.apply({for (final item in plan.items) item.id});
    expect((imported['purchases'] as List), hasLength(1));
    expect((imported['payments'] as List), hasLength(1));
    expect((imported['cards'] as List).single['closingDay'], isNull);
    expect((imported['cards'] as List).single['dueDay'], isNull);

    final repeated = planImport(rows, imported);
    expect(
      repeated.items.where(
        (item) => item.selectable && item.kind == 'purchase',
      ),
      isEmpty,
    );
    expect(
      repeated.items.where((item) => item.selectable && item.kind == 'payment'),
      isEmpty,
    );
  });

  test('blocks an ambiguous payment and card credit expense for review', () {
    const rows = [
      SheetRow('Novembro 2026', 7, 'expense', {
        'date': '2026-11-15',
        'description': 'fatura do cartão - outubro',
        'method': 'Pix',
        'type': 'Despesa',
        'amount': '50,00',
      }),
      SheetRow('Novembro 2026', 8, 'expense', {
        'date': '2026-11-16',
        'description': 'Juros de cartão',
        'method': 'Cartão de crédito',
        'type': 'Variável',
        'amount': '4,00',
      }),
      SheetRow('Novembro 2026', 9, 'expense', {
        'date': '',
        'description': 'Linha sem data',
        'method': 'Pix',
        'amount': '2,00',
        'incomplete': 'true',
        'missing': 'date',
      }),
    ];
    final plan = planImport(rows, {
      'cards': <dynamic>[],
      'entries': <dynamic>[],
      'purchases': <dynamic>[],
      'payments': <dynamic>[],
    });

    expect(plan.items.where((item) => item.kind == 'payment'), hasLength(1));
    expect(
      plan.items.singleWhere((item) => item.kind == 'payment').selectable,
      isFalse,
    );
    expect(
      plan.items.singleWhere((item) => item.title.contains('Juros')).selectable,
      isFalse,
    );
    expect(
      plan.items
          .singleWhere((item) => item.title.contains('Linha sem data'))
          .selectable,
      isFalse,
    );
  });

  test('keeps a purchase with inconsistent installment months in review', () {
    const card = SheetRow('Cartão de Crédito', 3, 'card', {
      'card': 'Cartão QA',
      'limit': '1000',
    });
    SheetRow purchase(int line, String part, String amount, String month) =>
        SheetRow('Cartão de Crédito', line, 'purchase', {
          'card': 'Cartão QA',
          'date': '2026-11-12',
          'description': 'Compra QA',
          'amount': '100,01',
          'partAmount': amount,
          'count': '3',
          'part': part,
          'firstMonth': month,
        });
    final plan = planImport([
      card,
      purchase(4, '1/3', '33,34', '2026-12'),
      purchase(5, '2/3', '33,34', '2027-02'),
    ], {});
    final flagged = plan.items.singleWhere((item) => item.kind == 'purchase');
    expect(flagged.selectable, isFalse);
    expect(flagged.detail, contains('divergente'));
  });

  test('refuses an orphaned purchase when its imported card is unchecked', () {
    const rows = [
      SheetRow('Cartão de Crédito', 10, 'card', {
        'card': 'Cartão QA',
        'limit': '1.000,00',
      }),
      SheetRow('Dezembro 2026', 12, 'purchase', {
        'card': 'Cartão QA',
        'date': '2026-11-12',
        'description': 'Compra simples',
        'amount': '20,00',
        'count': '1',
        'firstMonth': '2026-12',
      }),
    ];
    final plan = planImport(rows, {
      'cards': <dynamic>[],
      'entries': <dynamic>[],
      'purchases': <dynamic>[],
      'payments': <dynamic>[],
    });
    final purchase = plan.items.singleWhere((item) => item.kind == 'purchase');
    expect(() => plan.apply({purchase.id}), throwsA(isA<FormatException>()));
  });
}
