import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/statement_pdf_reader.dart';

void main() {
  test(
    'reads one signed bank movement per line with BRL amount and source line',
    () {
      final rows = readPdfStatement(
        'EXTRATO DA CONTA\n'
            'Data Descrição Valor\n'
            '01/10/2026 Salário Empresa 5.200,00\n'
            '02/10/2026 Mercado São José -R\$ 123,45\n',
        'conta.pdf',
      );

      expect(rows, hasLength(2));
      expect(rows.first.date, '2026-10-01');
      expect(rows.first.description, 'Salário Empresa');
      expect(rows.first.cents, 520000);
      expect(rows.first.line, 3);
      expect(rows.last.description, 'Mercado São José');
      expect(rows.last.cents, -12345);
      expect(rows.last.isCreditCard, isFalse);
    },
  );

  test(
    'uses the movement column and never imports a printed balance as a row',
    () {
      final rows = readPdfStatement(
        'Extrato de conta\n'
            'Data Descrição Valor Saldo\n'
            '01/10/2026 Pix recebido 100,00 1.100,00\n'
            '02/10/2026 Compra mercado -25,50 1.074,50\n'
            'Saldo final 1.074,50\n',
        'com-saldo.pdf',
      );

      expect(rows, hasLength(2));
      expect(rows.map((row) => row.cents), [10000, -2550]);
      expect(rows.map((row) => row.description), [
        'Pix recebido',
        'Compra mercado',
      ]);
    },
  );

  test(
    'accepts explicit D/C direction without guessing card sign conventions',
    () {
      final rows = readPdfStatement(
        'Data Histórico Valor\n'
            '03/10/2026 Transferência recebida 20,00 C\n'
            '04/10/2026 Pagamento de conta 15,00 D\n',
        'movimentos.pdf',
      );
      expect(rows.map((row) => row.cents), [2000, -1500]);
    },
  );

  test('accepts D/C markers directly after cent amounts', () {
    final rows = readPdfStatement(
      'Data Histórico Valor\n'
          '03/10/2026 Transferência recebida 20,00C\n'
          '04/10/2026 Pagamento de conta 15,00D\n',
      'marcadores-adjacentes.pdf',
    );
    expect(rows.map((row) => row.cents), [2000, -1500]);
  });

  test(
    'preserves positive card purchase amount and leaves card choice to the interface',
    () {
      final rows = readPdfStatement(
        'Fatura do Cartão de Crédito\n'
            'Data Descrição Valor\n'
            '10/10/2026 Compra online 199,90\n'
            '11/10/2026 Estorno -12,00\n',
        'fatura.pdf',
      );
      expect(rows.map((row) => row.cents), [19990, -1200]);
      expect(rows.every((row) => row.isCreditCard), isFalse);
    },
  );

  test(
    'preserves installment notation before the amount in single and balance-column PDFs',
    () {
      final invoiceRows = readPdfStatement(
        'Data Descrição Valor\n'
            '10/10/2026 Notebook parcela 03/10 150,00\n',
        'parcelas.pdf',
      );
      expect(invoiceRows.single.description, 'Notebook parcela 03/10');
      expect(invoiceRows.single.cents, 15000);

      final accountRows = readPdfStatement(
        'Data Descrição Valor Saldo\n'
            '10/10/2026 Parcelamento 03/10 150,00 1.200,00\n',
        'parcelas-com-saldo.pdf',
      );
      expect(accountRows.single.description, 'Parcelamento 03/10');
      expect(accountRows.single.cents, 15000);
    },
  );

  test('accepts an explicit negative sign before the BRL marker', () {
    final rows = readPdfStatement(
      'Data Descrição Valor\n'
          '01/10/2026 Compra -R\$ 12,90\n'
          '02/10/2026 Outra compra - R\$ 8,50\n',
      'sinal.pdf',
    );
    expect(rows.map((row) => row.cents), [-1290, -850]);
    expect(rows.map((row) => row.description), ['Compra', 'Outra compra']);
  });

  test('rejects contradictory explicit sign and debit/credit suffix', () {
    expect(
      () => readPdfStatement(
        'Data Descrição Valor\n01/10/2026 Compra +10,00 D\n',
        'sinal-incoerente.pdf',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('conflita'),
        ),
      ),
    );
  });

  test('rejects a saldo column placed before valor in the table heading', () {
    expect(
      () => readPdfStatement(
        'Data Descrição Saldo Valor\n01/10/2026 Compra 100,00 10,00\n',
        'ordem.pdf',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Valor precisa vir antes'),
        ),
      ),
    );
  });

  test(
    'does not mark a bank statement as card merely because a description mentions a card',
    () {
      final rows = readPdfStatement(
        'Data Descrição Valor\n01/10/2026 Pagamento cartão de crédito 200,00\n',
        'conta.pdf',
      );
      expect(rows.single.isCreditCard, isFalse);
    },
  );

  test(
    'rejects ambiguous multiple amounts if header does not name a balance column',
    () {
      expect(
        () => readPdfStatement(
          'Data Descrição Valor\n'
              '01/10/2026 Compra 10,00 110,00\n',
          'ambiguo.pdf',
        ),
        throwsA(
          isA<FormatException>()
              .having(
                (error) => error.message,
                'message',
                contains('ambiguo.pdf: linha 2'),
              )
              .having((error) => error.message, 'message', contains('ambígua')),
        ),
      );
    },
  );

  test(
    'rejects invalid dates and missing amounts with useful line numbers',
    () {
      expect(
        () => readPdfStatement(
          'Data Descrição Valor\n31/02/2026 Mercado 10,00\n',
          'data-invalida.pdf',
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('linha 2'),
          ),
        ),
      );
      expect(
        () => readPdfStatement(
          'Data Descrição Valor\n01/10/2026 Compra sem valor\n',
          'sem-valor.pdf',
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('linha 2'),
          ),
        ),
      );
    },
  );

  test('skips explicit invoice totals and balance summaries', () {
    final rows = readPdfStatement(
      'Fatura do cartão de crédito\n'
          'Total da fatura R\$ 450,00\n'
          'Saldo anterior R\$ 120,00\n'
          'Data Descrição Valor\n'
          '04/10/2026 Restaurante 50,00\n',
      'resumo.pdf',
    );
    expect(rows, hasLength(1));
    expect(rows.single.description, 'Restaurante');
  });

  test('refuses currency other than BRL', () {
    expect(
      () => readPdfStatement(
        'Data Descrição Valor\n01/10/2026 Store US\$ 10.00\n',
        'usd.pdf',
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('BRL'),
        ),
      ),
    );
  });
}
