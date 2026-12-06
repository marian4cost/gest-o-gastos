import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/nubank_pdf_parser.dart';

const _header =
    'Nubank\n'
    '01 DE NOVEMBRO DE 2026 a 30 DE NOVEMBRO DE 2026 VALORES EM R\$\n';

void main() {
  group('Nubank grouped account PDF', () {
    test('reads every operation type and reconciles daily and period totals', () {
      final rows = tryReadNubankPdfStatement(
        '$_header'
            'Total de entradas +26,00\n'
            'Total de saídas -18,00\n'
            'Movimentações\n'
            '01 NOV 2026 Total de entradas + 26,00\n'
            'Transferência recebida pelo Pix Pessoa Exemplo - 10,00\n'
            'Valor adicionado na conta por cartão Valor adicionado Pix no Crédito 5,00\n'
            'de crédito\n'
            'Crédito em conta 4,00\n'
            'Estorno - Transferência enviada pelo Pessoa Exemplo 7,00\n'
            'Pix\n'
            'Total de saídas - 18,00\n'
            'Transferência enviada pelo Pix Pessoa Exemplo - 8,00\n'
            'Compra no débito Mercado Exemplo 3,00\n'
            'Pagamento de fatura 5,00\n'
            'Débito em conta 2,00\n',
        'exemplo.pdf',
      )!;

      expect(rows, hasLength(8));
      expect(rows.map((row) => row.cents), [
        1000,
        500,
        400,
        700,
        -800,
        -300,
        -500,
        -200,
      ]);
      expect(rows.every((row) => row.date == '2026-11-01'), isTrue);
      expect(rows.every((row) => !row.isCreditCard), isTrue);
      expect(
        rows[1].description,
        'Valor adicionado na conta por cartão de crédito',
      );
      expect(rows[3].description, contains('pelo Pix'));
      expect(() => rows.clear(), throwsUnsupportedError);
    });

    test('assembles multiline values independently from delayed subtotals', () {
      final rows = tryReadNubankPdfStatement(
        '$_header'
            'Total de entradas\n+15,00\n'
            'Total de saídas\n-4,00\n'
            'Movimentações\n'
            '02 NOV 2026\n'
            'Total de entradas\n'
            'Valor adicionado na conta por\n'
            '+ 15,00\n'
            '5,00\n'
            'cartão de crédito\n'
            '10,00\n'
            'Valor adicionado na conta por\n'
            'cartão de crédito\n'
            'Total de saídas\n'
            'Transferência enviada pelo Pix\n'
            '- 4,00\n'
            'Pessoa Exemplo - •••.000.000-•• -\n'
            '4,00\n'
            'Banco Exemplo (000) Agência: 1 Conta: 12345-0\n',
        'exemplo.pdf',
      )!;

      expect(rows.map((row) => row.cents), [500, 1000, -400]);
      expect(
        rows.last.description,
        'Transferência enviada pelo Pix Pessoa Exemplo',
      );
      expect(rows.last.description, isNot(contains('12345')));
      expect(rows.last.line, 18);
    });

    test(
      'retains the section date when the next date precedes an old value',
      () {
        final rows = tryReadNubankPdfStatement(
          '$_header'
              'Movimentações\n'
              '03 NOV 2026\n'
              'Total de saídas\n'
              'Compra no débito Loja Exemplo\n'
              '04 NOV 2026\n'
              '- 3,00\n'
              'Total de entradas\n'
              'Valor adicionado na conta por\n'
              '3,00\n'
              '+ 5,00\n'
              '5,00\n'
              'cartão de crédito\n',
          'exemplo.pdf',
        )!;

        expect(rows.map((row) => row.date), ['2026-11-03', '2026-11-04']);
        expect(rows.map((row) => row.cents), [-300, 500]);
      },
    );

    test('preserves date and direction across page furniture', () {
      final rows = tryReadNubankPdfStatement(
        '$_header'
            'Total de entradas 0,00\nTotal de saídas 12,00\n'
            'Movimentações\n'
            '05 NOV 2026 Total de saídas -12,00\n'
            'Transferência enviada pelo Pix Pessoa Um 5,00\n'
            'Tem alguma dúvida? Entre em contato com o atendimento.\n'
            'Ouvidoria: 0800 000 0000\n'
            '1 de 2\n'
            '\fNubank\n'
            'CPF •••.000.000-•• Agência 1 Conta 12345-0\n'
            '01 DE NOVEMBRO DE 2026 a 30 DE NOVEMBRO DE 2026 VALORES EM R\$\n'
            'Banco Exemplo (000) Agência: 1 Conta: 12345-0\n'
            'Pagamento de fatura 7,00\n',
        'exemplo.pdf',
      )!;

      expect(rows.map((row) => row.cents), [-500, -700]);
      expect(rows.every((row) => row.date == '2026-11-05'), isTrue);
    });

    test(
      'leaves other statement and invoice formats to the generic reader',
      () {
        expect(
          tryReadNubankPdfStatement(
            'Nubank\nFatura do cartão\nData Descrição Valor\n'
                '05/11/2026 Compra exemplo 10,00\n',
            'exemplo.pdf',
          ),
          isNull,
        );
        expect(
          tryReadNubankPdfStatement(
            'Outro banco\nMovimentações\n'
                'Total de entradas 10,00\nTotal de saídas 5,00\n',
            'exemplo.pdf',
          ),
          isNull,
        );
      },
    );

    test('rejects a missing operation amount', () {
      expect(
        () => tryReadNubankPdfStatement(
          '$_header'
              'Total de entradas 0,00\nTotal de saídas 5,00\n'
              'Movimentações\n'
              '06 NOV 2026 Total de saídas -5,00\n'
              'Transferência enviada pelo Pix Pessoa Exemplo\n',
          'exemplo.pdf',
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'reason',
            contains('movimentação sem valor'),
          ),
        ),
      );
    });

    test(
      'rejects a subtotal mismatch instead of dropping an unknown movement',
      () {
        expect(
          () => tryReadNubankPdfStatement(
            '$_header'
                'Total de entradas 0,00\nTotal de saídas 9,00\n'
                'Movimentações\n'
                '07 NOV 2026 Total de saídas -9,00\n'
                'Pagamento de fatura 5,00\n'
                'Operação não reconhecida 4,00\n',
            'exemplo.pdf',
          ),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'reason',
              contains('subtotal diário'),
            ),
          ),
        );
      },
    );

    test('rejects a missing page through the period total', () {
      expect(
        () => tryReadNubankPdfStatement(
          '$_header'
              'Total de entradas 0,00\nTotal de saídas 12,00\n'
              'Movimentações\n'
              '08 NOV 2026 Total de saídas -5,00\n'
              'Pagamento de fatura 5,00\n',
          'exemplo.pdf',
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'reason',
            contains('total do período'),
          ),
        ),
      );
    });

    test('rejects conflicting subtotal signs and invalid dates', () {
      for (final heading in [
        '09 NOV 2026 Total de saídas +5,00',
        '31 NOV 2026 Total de saídas -5,00',
      ]) {
        expect(
          () => tryReadNubankPdfStatement(
            '$_header'
                'Total de entradas 0,00\nTotal de saídas 5,00\n'
                'Movimentações\n'
                '$heading\n'
                'Pagamento de fatura 5,00\n',
            'exemplo.pdf',
          ),
          throwsFormatException,
        );
      }
    });
  });
}
