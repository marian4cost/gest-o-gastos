import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/mercado_pago_invoice.dart';
import 'package:gestao_gastos/statement_document.dart';
import 'package:gestao_gastos/statement_import.dart';
import 'package:gestao_gastos/statement_pdf_reader.dart';

// Entirely synthetic: follows the issuer's structure without personal data.
const mercadoPagoInvoiceFixture = r'''
Mercado Pago
Essa é sua fatura de janeiro
Total a pagar R$ 0,00
Vence em 17/01/2027
Resumo da fatura
Consumos de 12/12 a 11/01 R$ 100,00
Pagamentos e créditos devolvidos R$ 100,00
Total R$ 0,00
Vencimento: 17/01/2027
Detalhes de consumo
Movimentações na fatura
Data Movimentações Valor em R$
07/01 Pagamento da fatura de janeiro/2027 R$ 100,00
Cartão Visa [************1111]
Data Movimentações Valor em R$
28/12 Mercado fictício R$ 30,00
Total R$ 30,00
Cartão Visa [************2222]
Data Movimentações Valor em R$
29/12 Loja fictícia - Parcela 02/03 R$ 20,00
30/12 Transporte fictício R$ 10,00
30/12 Transporte fictício R$ 10,00
04/01 Cinema fictício R$ 15,00
05/01 Restaurante fictício R$ 15,00
Total R$ 70,00
Vencimento: 17/01/2027
Seu cartão de crédito
Opções de pagamento
Fechamento da fatura 11/01/2027
Lançamentos futuros
17/02 Parcelamentos futuros R$ 200,00
Compras internacionais
17/01 Encargos demonstrativos R$ 5,00
''';

void main() {
  test('paid invoice consolidates card sections and excludes summaries', () {
    final rows = readPdfStatement(mercadoPagoInvoiceFixture, 'fatura.pdf');
    expect(
      identifyStatementDocument(mercadoPagoInvoiceFixture),
      StatementDocumentKind.invoice,
    );
    expect(mercadoPagoInvoiceDueMonth(mercadoPagoInvoiceFixture), '2027-01');
    expect(rows, hasLength(7));
    expect(rows.every((row) => row.isCreditCard), isTrue);
    expect(rows.first.cents, -10000);
    expect(rows[1].date, '2026-12-28');
    expect(rows.last.date, '2027-01-05');
    expect(rows.skip(1).fold(0, (sum, row) => sum + row.cents), 10000);
    expect(rows[2].description, contains('02/03'));
    expect(rows.any((row) => row.description.contains('1111')), isFalse);
  });

  test('plain extraction with separate table headings and subtotal values', () {
    final text = mercadoPagoInvoiceFixture
        .replaceAll(
          r'Data Movimentações Valor em R$',
          'Data\nMovimentações\nValor em R\$',
        )
        .replaceAll(
          r'28/12 Mercado fictício R$ 30,00',
          '28/12\nMercado fictício\nTotal\nValor em R\$\nR\$ 30,00',
        )
        .replaceAll(r'Total R$ 30,00', r'R$ 30,00')
        .replaceAll(r'Total R$ 70,00', 'Total\nR\$ 70,00');
    final rows = readPdfStatement(text, 'fatura.pdf');
    expect(rows, hasLength(7));
    expect(rows[1].description, 'Mercado fictício');
    expect(rows[1].cents, 3000);
  });

  test('payments and refunds printed positive remain credits', () {
    final text = mercadoPagoInvoiceFixture
        .replaceAll(
          r'30/12 Transporte fictício R$ 10,00',
          r'30/12 Estorno loja fictícia R$ 10,00',
        )
        .replaceAll(r'Total R$ 70,00', r'Total R$ 30,00');
    final rows = readPdfStatement(text, 'fatura.pdf');
    expect(rows.where((r) => r.cents < 0), hasLength(3));
  });

  for (final mutation in <String, String Function(String)>{
    'subtotal mismatch': (s) =>
        s.replaceAll(r'Total R$ 70,00', r'Total R$ 71,00'),
    'missing subtotal': (s) => s.replaceAll(r'Total R$ 70,00', ''),
    'invalid date': (s) => s.replaceAll('28/12 Mercado', '32/12 Mercado'),
    'missing value': (s) => s.replaceAll(
      r'05/01 Restaurante fictício R$ 15,00',
      '05/01 Restaurante fictício',
    ),
    'ambiguous value': (s) => s.replaceAll(
      r'05/01 Restaurante fictício R$ 15,00',
      r'05/01 Restaurante fictício R$ 15,00 R$ 20,00',
    ),
    'missing due date': (s) => s.replaceAll('17/01/2027', 'desconhecido'),
    'conflicting due month': (s) =>
        s.replaceFirst('Vencimento: 17/01/2027', 'Vencimento: 17/02/2027'),
  }.entries) {
    test('rejects ${mutation.key} before any save', () {
      expect(
        () => readPdfStatement(
          mutation.value(mercadoPagoInvoiceFixture),
          'fatura.pdf',
        ),
        throwsFormatException,
      );
    });
  }

  test('account statements do not use the invoice parser', () {
    expect(
      tryReadMercadoPagoInvoice(
        'Mercado Pago\nExtrato da conta\nSaldo inicial R\$ 0,00',
        'conta.pdf',
      ),
      isNull,
    );
  });

  test(
    'import keeps legitimate identical charges, skips payments and deduplicates',
    () {
      final rows = readPdfStatement(mercadoPagoInvoiceFixture, 'fatura.pdf');
      var ledger = <String, dynamic>{
        'entries': <dynamic>[],
        'cards': <dynamic>[
          {
            'id': 'mp',
            'name': 'Cartão fictício',
            'dueDay': 17,
            'closingDay': 11,
          },
        ],
        'purchases': <dynamic>[],
        'payments': <dynamic>[],
      };
      StatementImportPlan plan() => planStatementImport(
        rows,
        ledger,
        from: '2026-12-01',
        to: '2027-01-31',
        cardId: 'mp',
        billMonth: '2027-01',
        positiveCardCharges: true,
      );
      final first = plan();
      final selected = first.items
          .where((item) => item.selectable)
          .map((item) => item.id)
          .toSet();
      expect(selected, hasLength(6));
      ledger = first.apply(selected);
      final purchases = ledger['purchases'] as List;
      expect(purchases, hasLength(6));
      expect(
        purchases.every((p) => p['count'] == 1 && p['firstMonth'] == '2027-01'),
        isTrue,
      );
      expect(ledger['entries'], isEmpty);
      expect(ledger['payments'], isEmpty);
      expect(plan().items.where((item) => item.selectable), isEmpty);
    },
  );
}
