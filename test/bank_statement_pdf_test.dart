import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/statement_pdf_reader.dart';

void main() {
  group('Nubank PDF', () {
    test('reads wrapped dated purchases and ignores invoice totals', () {
      final rows = readPdfStatement(
        'Fatura do cartão de crédito\n'
            'Data Descrição Valor\n'
            '04/11/2026 Compra parcelada\n'
            'Loja de exemplo parcela 02/06\n'
            'R\$ 39,90\n'
            'Total da fatura R\$ 39,90\n',
        'nubank.pdf',
      );

      expect(rows, hasLength(1));
      expect(rows.single.date, '2026-11-04');
      expect(
        rows.single.description,
        'Compra parcelada Loja de exemplo parcela 02/06',
      );
      expect(rows.single.cents, 3990);
    });
  });

  group('Inter PDF', () {
    test('uses weekday date headings and skips daily balance lines', () {
      final rows = readPdfStatement(
        'Extrato da conta\n'
            '10 de novembro de 2026 Saldo do dia: R\$ 1.250,00 Valor Saldo por transação\n'
            'Pix recebido 850,00 1.250,00\n'
            '11 de novembro de 2026 Saldo do dia: R\$ 1.224,50\n'
            'Pagamento de conta -25,50 1.224,50\n'
            'Saldo final R\$ 1.224,50\n',
        'inter.pdf',
      );

      expect(rows, hasLength(2));
      expect(rows.map((row) => row.date), ['2026-11-10', '2026-11-11']);
      expect(rows.map((row) => row.cents), [85000, -2550]);
    });

    test(
      'keeps an investment yield as an inflow instead of treating it as a summary',
      () {
        final rows = readPdfStatement(
          'Extrato 2026\n'
              '12/11 Rendimento líquido da aplicação 1,25\n',
          'inter.pdf',
        );

        expect(rows, hasLength(1));
        expect(rows.single.date, '2026-11-12');
        expect(rows.single.description, 'Rendimento líquido da aplicação');
        expect(rows.single.cents, 125);
      },
    );

    test('keeps the date group across repeated page table headers', () {
      final rows = readPdfStatement(
        'Extrato 2026\n'
            '10 de novembro de 2026 Saldo do dia: R\$ 10,00 Valor Saldo por transação\n'
            'Pix enviado -3,00 7,00\n'
            'Data Descrição Valor Saldo por transação\n'
            'Compra no débito -2,00 5,00\n',
        'inter.pdf',
      );

      expect(rows, hasLength(2));
      expect(rows.map((row) => row.date), ['2026-11-10', '2026-11-10']);
      expect(rows.map((row) => row.cents), [-300, -200]);
    });
  });

  group('Mercado Pago PDF', () {
    test(
      'keeps the transaction under its date group and excludes balance totals',
      () {
        final rows = readPdfStatement(
          'Movimentações da conta\n'
              '06 nov 2026\n'
              'Compra de exemplo\n'
              'Loja demonstrativa\n'
              '- R\$ 18,75\n'
              'Saldo do dia R\$ 92,00\n'
              'Total de movimentações R\$ 18,75\n',
          'mercado-pago.pdf',
        );

        expect(rows, hasLength(1));
        expect(rows.single.date, '2026-11-06');
        expect(rows.single.description, 'Compra de exemplo Loja demonstrativa');
        expect(rows.single.cents, -1875);
      },
    );

    test('recognizes balance headings split across extracted text lines', () {
      final rows = readPdfStatement(
        'Extrato da conta\n'
            'Data Descrição ID da operação\n'
            'Valor\n'
            'Saldo\n'
            '02/11/2026 Pagamento de exemplo 123456789012 -12,00 88,00\n'
            'Saldo final 88,00\n',
        'mercado-pago.pdf',
      );

      expect(rows, hasLength(1));
      expect(rows.single.description, 'Pagamento de exemplo');
      expect(rows.single.cents, -1200);
    });

    test('joins a description placed before its dated value columns', () {
      final rows = readPdfStatement(
        'Extrato da conta\n'
            'Data Descrição ID da operação Valor Saldo\n'
            'Pagamento de exemplo\n'
            '02/11/2026 123456789012 -12,00 88,00\n',
        'mercado-pago.pdf',
      );

      expect(rows, hasLength(1));
      expect(rows.single.description, 'Pagamento de exemplo');
      expect(rows.single.cents, -1200);
    });

    test('does not import PDF service footers or lose the date after them', () {
      final rows = readPdfStatement(
        'Extrato 2026\n'
            '10 de novembro de 2026 Saldo do dia: R\$ 10,00 Valor Saldo por transação\n'
            'Pix enviado -3,00 7,00\n'
            'Fale com a gente SAC, Ouvidoria e atendimento\n'
            'www.exemplo.test/08001234567\n'
            'Compra no débito -2,00 5,00\n',
        'mercado-pago.pdf',
      );

      expect(rows, hasLength(2));
      expect(rows.map((row) => row.date), ['2026-11-10', '2026-11-10']);
      expect(rows.map((row) => row.cents), [-300, -200]);
    });

    test('keeps an integer followed by d in a reserve description', () {
      final rows = readPdfStatement(
        'Extrato da conta\n'
            'Data Descrição ID da operação Valor Saldo\n'
            'Dinheiro reservado\n'
            '05/11/2026 123456789 -4,00 6,00\n'
            'Reserva exemplo 17d\n'
            'Pix recebido Pessoa Exemplo\n'
            '06/11/2026 123456790 2,00 8,00\n',
        'mercado-pago.pdf',
      );

      expect(rows, hasLength(2));
      expect(rows.first.cents, -400);
      expect(rows.first.description, 'Dinheiro reservado Reserva exemplo 17d');
      expect(rows.last.cents, 200);
      expect(rows.last.description, 'Pix recebido Pessoa Exemplo');
    });
  });
}
