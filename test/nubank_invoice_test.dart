import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/nubank_invoice.dart';
import 'package:gestao_gastos/statement_pdf_reader.dart';
import 'package:gestao_gastos/statement_document.dart';
import 'fixtures/nubank_invoice_fixture.dart';

void main() {
  test(
    'Nubank separates table rows from payment proposals and financing details',
    () {
      final rows = readPdfStatement(nubankInvoiceFixture, 'fatura.pdf');
      expect(rows, hasLength(4));
      expect(nubankInvoiceDueMonth(nubankInvoiceFixture), '2027-01');
      expect(
        identifyStatementDocument(nubankInvoiceFixture),
        StatementDocumentKind.invoice,
      );
      expect(rows.map((r) => r.cents), [3000, -10000, 11000, 2000]);
      expect(rows.first.date, '2026-12-27');
      expect(rows.first.description, 'Mercado fictício - Parcela 2/3');
      expect(rows.every((r) => r.isCreditCard), isTrue);
      expect(rows[2].ownTransfer, isTrue);
      expect(rows[2].transferPrincipal, 10000);
      expect(rows[3].ownTransfer, isFalse);
      expect(rows[3].transferPrincipal, 1900);
      expect(nubankInvoiceRoundingDifference(nubankInvoiceFixture, rows), 0);
    },
  );
  test('issuer rounding does not rewrite transaction values', () {
    final text = nubankInvoiceFixture.replaceFirst(
      r'Total a pagar R$ 160,00',
      r'Total a pagar R$ 160,02',
    );
    final rows = readPdfStatement(text, 'fatura.pdf');
    expect(rows.last.cents, 2000);
    expect(nubankInvoiceRoundingDifference(text, rows), -2);
  });
  test('wrapped descriptions and separate amounts keep their source order', () {
    final text = nubankInvoiceFixture.replaceFirst(
      r'27 DEZ •••• 1111 Mercado fictício - Parcela 2/3 R$ 30,00',
      '27 DEZ\n•••• 1111\nMercado fictício - Parcela 2/3\nR\$ 30,00',
    );
    final rows = readPdfStatement(text, 'fatura.pdf');
    expect(rows.first.description, 'Mercado fictício - Parcela 2/3');
    expect(rows.first.cents, 3000);
  });
  for (final mutation in <String, String Function(String)>{
    'missing row amount': (s) => s.replaceFirst(
      r'29 DEZ Pagamento em 29 DEZ −R$ 100,00',
      '29 DEZ Pagamento em 29 DEZ',
    ),
    'invalid date': (s) => s.replaceFirst('27 DEZ', '32 DEZ'),
    'large reconciliation mismatch': (s) =>
        s.replaceFirst(r'Total a pagar R$ 160,00', r'Total a pagar R$ 160,03'),
    'truncated summary': (s) =>
        s.replaceFirst(r'Fatura anterior R$ 100,00', ''),
    'missing own transfer detail': (s) =>
        s.replaceFirst(r'valor da transação de R$ 100,00', 'sem detalhamento'),
  }.entries) {
    test('rejects ${mutation.key} before importing', () {
      expect(
        () => readPdfStatement(
          mutation.value(nubankInvoiceFixture),
          'fatura.pdf',
        ),
        throwsFormatException,
      );
    });
  }
}
