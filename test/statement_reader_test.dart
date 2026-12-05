import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/statement_reader.dart';

Uint8List _bytes(String value) => Uint8List.fromList(utf8.encode(value));

void main() {
  group('CSV statements', () {
    test('reads Nubank account export and retains signed values and IDs', () {
      final rows = readStatement(
        _bytes(
          'Data,Valor,Identificador,Descrição\n'
          '01/10/2026,1250.50,id-in,Salário\n'
          '02/10/2026,-34.90,id-out,"Mercado, bairro"\n',
        ),
        'nubank.csv',
      );

      expect(rows, hasLength(2));
      expect(rows[0].date, '2026-10-01');
      expect(rows[0].description, 'Salário');
      expect(rows[0].cents, 125050);
      expect(rows[0].externalId, 'id-in');
      expect(rows[0].line, 2);
      expect(rows[1].cents, -3490);
      expect(rows[1].description, 'Mercado, bairro');
      expect(rows[1].accountKey, isNull);
      expect(rows.every((row) => !row.isCreditCard), isTrue);
    });

    test(
      'reads semicolon CSV with Brazilian decimals, quoted delimiters and debit/credit hints',
      () {
        final rows = readStatement(
          _bytes(
            'Data;Descrição;Valor;Tipo;Identificador\r\n'
            '03/10/2026;"Loja; unidade 2";1.234,56;Débito;a-1\r\n'
            '04/10/2026;Reembolso;10,25;Crédito;a-2\r\n',
          ),
          'extrato.csv',
        );
        expect(rows.map((row) => row.cents), [-123456, 1025]);
        expect(rows.first.description, 'Loja; unidade 2');
        expect(rows.first.externalId, 'a-1');
        expect(rows.last.date, '2026-10-04');
      },
    );

    test(
      'reads tab-separated date/title/amount credit-card export preserving positive sign',
      () {
        final rows = readStatement(
          _bytes(
            'date\ttitle\tamount\n'
            '2026-11-05\tCoffee, downtown\t12.34\n',
          ),
          'card.csv',
        );
        expect(rows.single.date, '2026-11-05');
        expect(rows.single.description, 'Coffee, downtown');
        expect(rows.single.cents, 1234);
        expect(rows.single.isCreditCard, isFalse);
      },
    );

    test('does not silently drop incomplete transaction rows', () {
      expect(
        () => readStatement(
          _bytes('Data,Descrição,Valor\n03/10/2026,Compra,\n'),
          'bad.csv',
        ),
        throwsA(
          isA<FormatException>()
              .having(
                (error) => error.message,
                'message',
                contains('bad.csv: linha 2'),
              )
              .having((error) => error.message, 'message', contains('valor')),
        ),
      );
    });

    test('ignores only an explicit balance row', () {
      final rows = readStatement(
        _bytes(
          'Data,Descrição,Valor\n'
          '01/10/2026,Saldo anterior,1000.00\n'
          '02/10/2026,Compra,15.00\n',
        ),
        'balance.csv',
      );
      expect(rows, hasLength(1));
      expect(rows.single.description, 'Compra');
    });

    test(
      'supports quoted multiline values and American thousands notation',
      () {
        final rows = readStatement(
          _bytes(
            'date,title,amount,id\n'
            '2026-01-02,"Coffee\nwith friend","1,234.56",ref-1\n',
          ),
          'quoted.csv',
        );
        expect(rows.single.description, 'Coffee\nwith friend');
        expect(rows.single.line, 2);
        expect(rows.single.cents, 123456);
      },
    );
  });

  group('OFX statements', () {
    test(
      'reads OFX 1 SGML bank transactions and returns opaque hashed account key',
      () {
        final rows = readStatement(
          _bytes(
            'OFXHEADER:100\nDATA:OFXSGML\nVERSION:102\n\n'
            '<OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><CURDEF>BRL'
            '<BANKACCTFROM><BANKID>001<ACCTID>123456789<ACCTTYPE>CHECKING</BANKACCTFROM>'
            '<BANKTRANLIST><STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20261001120000[-3:BRT]'
            '<TRNAMT>-25,90<FITID>fit-001<NAME>Padaria &amp; Café<MEMO>Compra local</STMTTRN>'
            '</BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>',
          ),
          'bank.ofx',
        );
        expect(rows, hasLength(1));
        expect(rows.single.date, '2026-10-01');
        expect(rows.single.description, 'Padaria & Café — Compra local');
        expect(rows.single.cents, -2590);
        expect(rows.single.externalId, 'fit-001');
        expect(rows.single.accountKey, startsWith('ofx-'));
        expect(rows.single.accountKey, isNot(contains('123456789')));
        expect(rows.single.isCreditCard, isFalse);
      },
    );

    test('reads OFX 2 XML card statement and marks explicit card source', () {
      final rows = readStatement(
        _bytes(
          '<?xml version="1.0" encoding="UTF-8"?>\n'
          '<OFX><CREDITCARDMSGSRSV1><CCSTMTTRNRS><CCSTMTRS><CURDEF>BRL</CURDEF>'
          '<CCACCTFROM><ACCTID>card-secret</ACCTID></CCACCTFROM><BANKTRANLIST>'
          '<STMTTRN><TRNTYPE>DEBIT</TRNTYPE><DTPOSTED>20261106100500.000[-3:BRT]</DTPOSTED>'
          '<TRNAMT>42.50</TRNAMT><FITID>cc-55</FITID><NAME>Online Store</NAME></STMTTRN>'
          '<STMTTRN><TRNTYPE>CREDIT</TRNTYPE><DTPOSTED>20261107100500</DTPOSTED>'
          '<TRNAMT>-12.00</TRNAMT><FITID>cc-56</FITID><MEMO>Payment received</MEMO></STMTTRN>'
          '</BANKTRANLIST><LEDGERBAL><BALAMT>30.50</BALAMT></LEDGERBAL>'
          '</CCSTMTRS></CCSTMTTRNRS></CREDITCARDMSGSRSV1></OFX>',
        ),
        'card.xml',
      );
      expect(rows.map((row) => row.cents), [4250, -1200]);
      expect(rows.map((row) => row.isCreditCard), [true, true]);
      expect(rows.map((row) => row.externalId), ['cc-55', 'cc-56']);
      expect(rows.first.accountKey, startsWith('ofx-'));
      expect(rows.first.accountKey, isNot(contains('card-secret')));
    });

    test(
      'rejects non-BRL currency rather than silently changing the amount',
      () {
        expect(
          () => readStatement(
            _bytes(
              '<OFX><CURDEF>USD</CURDEF><STMTTRN><DTPOSTED>20260101</DTPOSTED>'
              '<TRNAMT>10</TRNAMT><NAME>Thing</NAME></STMTTRN></OFX>',
            ),
            'usd.ofx',
          ),
          throwsA(
            isA<FormatException>().having(
              (error) => error.message,
              'message',
              contains('USD'),
            ),
          ),
        );
      },
    );

    test('reports incomplete OFX records with source line number', () {
      expect(
        () => readStatement(
          _bytes(
            'OFXHEADER:100\nDATA:OFXSGML\n<OFX><CURDEF>BRL</CURDEF>\n'
            '<STMTTRN>\n<TRNAMT>-5.00\n<NAME>Missing date</NAME>\n</STMTTRN></OFX>',
          ),
          'broken.ofx',
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('broken.ofx: linha 4'),
          ),
        ),
      );
    });

    test('rejects multiple statements and a truncated OFX transaction', () {
      for (final sample in [
        '<OFX><STMTRS><CURDEF>BRL</CURDEF></STMTRS><CCSTMTRS></CCSTMTRS></OFX>',
        '<OFX><CURDEF>BRL</CURDEF><STMTTRN><DTPOSTED>20260101</DTPOSTED></OFX>',
      ]) {
        expect(
          () => readStatement(_bytes(sample), 'incompleto.ofx'),
          throwsFormatException,
        );
      }
    });
  });
}
