import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/finance.dart';
import 'package:gestao_gastos/category_management.dart';
import 'package:gestao_gastos/statement_import.dart';
import 'package:gestao_gastos/statement_reader.dart';
import 'package:gestao_gastos/statement_pdf_reader.dart';
import 'fixtures/nubank_invoice_fixture.dart';

void main() {
  const name = 'Maria Pessoa Fictícia';
  test('requires full names and deduplicates spelling with accents', () {
    expect(
      validateOwnTransferNames(' $name \nMARIA PESSOA FICTICIA').length,
      1,
    );
    expect(() => validateOwnTransferNames('Maria'), throwsFormatException);
    expect(validateOwnTransferNames(''), isEmpty);
  });
  test('matches the exact recipient only within transfer descriptions', () {
    bool own(String s, {bool financed = false}) => isOwnTransfer(
      {'description': s, 'financedTransfer': financed},
      names: [name],
    );
    expect(
      own('Transferência enviada pelo Pix - $name - Banco fictício'),
      isTrue,
    );
    expect(
      own('Transferência recebida pelo Pix $name - Banco fictício'),
      isTrue,
    );
    expect(own('Pix recebido: MARIA PESSOA FICTICIA'), isTrue);
    expect(own('Pix enviado $name Junior'), isFalse);
    expect(own('Pix enviado Maria'), isFalse);
    expect(own('Restaurante $name'), isFalse);
    expect(own('$name - Parcela 1/2'), isFalse);
    expect(own('$name - Parcela 1/2', financed: true), isTrue);
    expect(own('Limite convertido em saldo na sua conta do Nubank'), isTrue);
    expect(
      isOwnTransfer({
        'description': 'Transferência própria',
        'ownTransfer': false,
      }),
      isFalse,
    );
  });
  test(
    'current profile changes apply to old entries without rewriting the ledger',
    () {
      final original = <String, dynamic>{
        'entries': [
          {
            'id': 'self',
            'date': '2026-11-03',
            'description': 'Pix enviado $name',
            'kind': 'expense',
            'amount': 10000,
            'status': 'settled',
          },
        ],
        'cards': [],
        'purchases': [],
        'payments': [],
      };
      final before = jsonEncode(original);
      final own = analysisLedgerForProfile(original, name);
      expect(monthSummary(own, '2026-11').expenses, 0);
      expect(categoryExpenses(own, '2026-11'), isEmpty);
      expect(
        monthSummary(
          analysisLedgerForProfile(original, 'Outro Nome Fictício'),
          '2026-11',
        ).expenses,
        10000,
      );
      expect(
        monthSummary(
          analysisLedgerForProfile(original, 'Maria'),
          '2026-11',
        ).expenses,
        10000,
      );
      expect(jsonEncode(original), before);
    },
  );
  test(
    'own account flows are not income or expense; fees and invoice debt remain',
    () {
      final ledger = <String, dynamic>{
        'entries': [
          {
            'id': 'in',
            'date': '2026-11-03',
            'description': 'Pix recebido $name',
            'kind': 'income',
            'amount': 10000,
            'status': 'settled',
          },
          {
            'id': 'out',
            'date': '2026-11-03',
            'description': 'Pix enviado $name',
            'kind': 'expense',
            'amount': 10000,
            'status': 'settled',
          },
          {
            'id': 'salary',
            'date': '2026-11-04',
            'description': 'Salário fictício',
            'kind': 'income',
            'amount': 30000,
            'status': 'settled',
          },
          {
            'id': 'food',
            'date': '2026-11-05',
            'description': 'Mercado fictício',
            'kind': 'expense',
            'amount': 5000,
            'status': 'settled',
          },
        ],
        'cards': [
          {'id': 'c', 'name': 'Fictício', 'dueDay': 25, 'closingDay': 18},
        ],
        'purchases': [
          {
            'id': 'credit',
            'cardId': 'c',
            'date': '2026-11-02',
            'description': 'Limite convertido em saldo na sua conta do Nubank',
            'amount': 11000,
            'transferPrincipal': 10000,
            'firstMonth': '2026-11',
            'count': 1,
          },
          {
            'id': 'shop',
            'cardId': 'c',
            'date': '2026-11-02',
            'description': 'Loja fictícia',
            'amount': 500,
            'firstMonth': '2026-11',
            'count': 1,
          },
        ],
        'payments': [],
      };
      final own = analysisLedgerForProfile(ledger, name);
      final summary = monthSummary(own, '2026-11');
      expect(summary.income, 30000);
      expect(summary.cashIn, 30000);
      expect(summary.expenses, 6500);
      expect(summary.cashOut, 5000);
      expect(summary.categories.values.fold(0, (a, b) => a + b), 6500);
      expect(
        categoryExpenses(own, '2026-11').fold(0, (sum, e) => sum + e.amount),
        6500,
      );
      expect(statements(own).single.total, 11500);
    },
  );
  test('installment principal allocation conserves cents across months', () {
    final entry = <String, dynamic>{
      'ownTransfer': true,
      'amount': 10001,
      'transferPrincipal': 9001,
      'count': 3,
    };
    expect(consumptionAmount(entry, 3334, installmentNumber: 1), 333);
    expect(consumptionAmount(entry, 3334, installmentNumber: 2), 334);
    expect(consumptionAmount(entry, 3333, installmentNumber: 3), 333);
  });
  test(
    'account preview excludes own transfers and never stores analysis identity',
    () {
      final ledger = analysisLedgerForProfile({
        'cards': [],
        'entries': [],
        'purchases': [],
        'payments': [],
      }, name);
      final rows = [
        StatementRow(
          date: '2026-11-03',
          description: 'Pix enviado $name - Banco fictício',
          cents: -1000,
          externalId: null,
          accountKey: null,
          line: 1,
        ),
        const StatementRow(
          date: '2026-11-04',
          description: 'Pix enviado Outra Pessoa Fictícia',
          cents: -2000,
          externalId: null,
          accountKey: null,
          line: 2,
        ),
      ];
      final plan = planStatementImport(
        rows,
        ledger,
        from: '2026-11-01',
        to: '2026-11-30',
      );
      expect(plan.items.map((i) => i.selectable), [false, true]);
      final result = plan.apply(
        plan.items.where((i) => i.selectable).map((i) => i.id).toSet(),
      );
      expect((result['entries'] as List).length, 1);
      expect(result.containsKey('_profileName'), isFalse);
      expect(ledger.containsKey('_profileName'), isTrue);
    },
  );
  test(
    'import keeps debt, excludes own principal from spending and deduplicates',
    () {
      final rows = readPdfStatement(nubankInvoiceFixture, 'fatura.pdf');
      var ledger = <String, dynamic>{
        'cards': [
          {'id': 'card', 'name': 'Fictício', 'closingDay': 18, 'dueDay': 25},
        ],
        'entries': [],
        'purchases': [],
        'payments': [],
      };
      StatementImportPlan plan() => planStatementImport(
        rows,
        ledger,
        from: '2026-12-01',
        to: '2027-01-31',
        cardId: 'card',
        billMonth: '2027-01',
        positiveCardCharges: true,
      );
      final first = plan();
      expect(first.items.where((i) => i.selectable), hasLength(3));
      expect(
        first.items.where((i) => !i.selectable).single.note,
        contains('Pagamento de fatura'),
      );
      ledger = first.apply(
        first.items.where((i) => i.selectable).map((i) => i.id).toSet(),
      );
      expect(statements(ledger).single.total, 16000);
      expect(monthSummary(ledger, '2027-01').expenses, 6000);
      expect(ledger['payments'], isEmpty);
      expect(ledger['entries'], isEmpty);
      expect(plan().items.where((i) => i.selectable), isEmpty);
      final aliases = analysisLedgerForProfile(ledger, 'Ana Pessoa Fictícia');
      expect(monthSummary(aliases, '2027-01').expenses, 4100);
      expect(statements(aliases).single.total, 16000);
    },
  );
}
