import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/statement_import.dart';
import 'package:gestao_gastos/statement_pdf_reader.dart';

void main() {
  test(
    'PDF account export keeps identical same-day purchases on first import and blocks reimport',
    () {
      const text =
          'Data Descrição Valor\n'
          '05/11/2026 Café da manhã -18,00\n'
          '05/11/2026 Café da manhã -18,00\n';
      final rows = readPdfStatement(text, 'conta.pdf');
      final emptyLedger = {
        'cards': <dynamic>[],
        'entries': <dynamic>[],
        'purchases': <dynamic>[],
        'payments': <dynamic>[],
      };
      final firstPreview = planStatementImport(
        rows,
        emptyLedger,
        from: '2026-11-01',
        to: '2026-11-30',
      );

      expect(firstPreview.items, hasLength(2));
      expect(firstPreview.items.every((item) => item.selectable), isTrue);
      final imported = firstPreview.apply(
        firstPreview.items.map((item) => item.id).toSet(),
      );
      expect(imported['entries'], hasLength(2));

      final repeatedPreview = planStatementImport(
        rows,
        imported,
        from: '2026-11-01',
        to: '2026-11-30',
      );

      expect(repeatedPreview.items, hasLength(2));
      expect(repeatedPreview.items.every((item) => !item.selectable), isTrue);
      expect(
        repeatedPreview.apply(
          repeatedPreview.items.map((item) => item.id).toSet(),
        )['entries'],
        hasLength(2),
      );
    },
  );

  test(
    'PDF invoice payment stays out of account expenses while installment charge is reviewed as one purchase',
    () {
      final accountRows = readPdfStatement(
        'Data Descrição Valor\n'
            '10/11/2026 Pagamento fatura cartão -150,00\n',
        'conta.pdf',
      );
      final accountPreview = planStatementImport(
        accountRows,
        {
          'cards': <dynamic>[],
          'entries': <dynamic>[],
          'purchases': <dynamic>[],
          'payments': <dynamic>[],
        },
        from: '2026-11-01',
        to: '2026-11-30',
      );

      expect(accountPreview.items.single.kind, 'review');
      expect(accountPreview.items.single.selectable, isFalse);
      expect(accountPreview.items.single.note, contains('Gastos → Cartão'));
      expect(
        accountPreview.apply({accountPreview.items.single.id})['entries'],
        isEmpty,
      );

      final invoiceRows = readPdfStatement(
        'Fatura do Cartão de Crédito\n'
            'Data Descrição Valor\n'
            '10/11/2026 Notebook parcela 03/10 150,00\n',
        'fatura.pdf',
      );
      expect(invoiceRows.single.description, 'Notebook parcela 03/10');

      final invoicePreview = planStatementImport(
        invoiceRows,
        {
          'cards': [
            {'id': 'cartao-1', 'name': 'Cartão principal'},
          ],
          'entries': <dynamic>[],
          'purchases': <dynamic>[],
          'payments': <dynamic>[],
        },
        from: '2026-11-01',
        to: '2026-11-30',
        cardId: 'cartao-1',
        billMonth: '2026-11',
        positiveCardCharges: true,
      );

      expect(invoicePreview.items.single.kind, 'purchase');
      expect(invoicePreview.items.single.selectable, isTrue);
      expect(
        invoicePreview.items.single.note,
        contains('parcela já foi registrada'),
      );
      final invoiceLedger = invoicePreview.apply({
        invoicePreview.items.single.id,
      });
      final purchases = invoiceLedger['purchases'] as List;
      expect(purchases, hasLength(1));
      expect(purchases.single['amount'], 15000);
      expect(purchases.single['count'], 1);
      expect(invoiceLedger['entries'], isEmpty);
    },
  );
}
