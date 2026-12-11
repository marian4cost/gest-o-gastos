import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:gestao_gastos/statement_document.dart';
import 'package:gestao_gastos/statement_page.dart';

const _channel = MethodChannel('gastos/documentos');

Future<void> _wait(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 60 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(done(), isTrue);
}

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));
  test('bill payment is not mistaken for an invoice document', () {
    expect(
      identifyStatementDocument(
        'Extrato da conta\nSaldo inicial 0,00\nPagamento de fatura -20,00',
      ),
      StatementDocumentKind.account,
    );
    expect(
      identifyStatementDocument('Fatura do cartão\nTotal desta fatura 20,00'),
      StatementDocumentKind.invoice,
    );
    expect(
      identifyStatementDocument(
        'Data Descrição Valor\nPagamento de fatura -20,00',
      ),
      StatementDocumentKind.unknown,
    );
  });

  testWidgets(
    'create a card inside the invoice preview then import charges only',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(480, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        _channel,
        (_) async => {
          'name': 'fatura-exemplo.pdf',
          'pdfText':
              'Fatura do cartão\nData Descrição Valor\n01/12/2026 Mercado teste 40,00\n02/12/2026 Cinema teste 15,00\n03/12/2026 Pagamento de fatura -10,00\n',
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
      var ledger = <String, dynamic>{
        'cards': <dynamic>[],
        'entries': <dynamic>[],
        'purchases': <dynamic>[],
        'payments': <dynamic>[],
      };
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: StatementPage(
                ledger: ledger,
                referenceMonth: '2026-12',
                onSave: (next) async {
                  setState(() => ledger = next);
                },
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() => tester.tap(find.text('Escolher extrato')));
      await _wait(
        tester,
        () => find.text('Cadastrar cartão e continuar').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('Cadastrar cartão e continuar'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Cartão exemplo',
      );
      await tester.tap(find.text('Salvar cartão'));
      await tester.pumpAndSettle();
      expect((ledger['cards'] as List).single['name'], 'Cartão exemplo');
      expect(find.textContaining('2 selecionado(s)'), findsOneWidget);
      await tester.tap(find.text('Confirmar importação'));
      await tester.pumpAndSettle();
      expect((ledger['purchases'] as List).map((e) => e['amount']), [
        4000,
        1500,
      ]);
      expect(ledger['entries'], isEmpty);
      expect(ledger['payments'], isEmpty);
      expect(find.textContaining('0 selecionado(s)'), findsOneWidget);
    },
  );

  testWidgets('Mercado Pago uses due month and charge signs from its format', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(480, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      _channel,
      (_) async => {
        'name': 'fatura-ficticia.pdf',
        'pdfText': r'''
Mercado Pago
Resumo da fatura
Total R$ 0,00
Vencimento: 17/01/2027
Detalhes de consumo
Movimentações na fatura
Data Movimentações Valor em R$
28/12 Pagamento da fatura R$ 10,00
29/12 Pagamento da fatura R$ 20,00
Cartão Visa [************1111]
Data Movimentações Valor em R$
27/12 Mercado fictício R$ 30,00
Total R$ 30,00
Seu cartão de crédito
''',
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
    var ledger = <String, dynamic>{
      'cards': <dynamic>[
        {
          'id': 'mp',
          'name': 'Mercado Pago fictício',
          'dueDay': 17,
          'closingDay': 11,
        },
      ],
      'entries': <dynamic>[],
      'purchases': <dynamic>[],
      'payments': <dynamic>[],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatementPage(
            ledger: ledger,
            referenceMonth: '2026-12',
            onSave: (next) async => ledger = next,
          ),
        ),
      ),
    );
    await tester.runAsync(() => tester.tap(find.text('Escolher extrato')));
    await _wait(
      tester,
      () => find.text('Cadastrar outro cartão').evaluate().isNotEmpty,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mercado Pago fictício').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('1 selecionado(s)'), findsOneWidget);
    expect(find.text('janeiro de 2027'), findsOneWidget);
    await tester.tap(find.text('Confirmar importação'));
    await tester.pumpAndSettle();
    final purchase = (ledger['purchases'] as List).single;
    expect(purchase['amount'], 3000);
    expect(purchase['firstMonth'], '2027-01');
    expect(ledger['entries'], isEmpty);
    expect(ledger['payments'], isEmpty);
  });
}
