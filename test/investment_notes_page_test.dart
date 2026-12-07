import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/design_system.dart';
import 'package:gestao_gastos/investment_portfolio.dart';
import 'package:gestao_gastos/investments_page.dart';

void main() {
  final vertical = find.byWidgetPredicate(
    (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
  );
  Widget host(
    Map<String, dynamic> ledger, {
    bool hidden = false,
    Future<void> Function(Map<String, dynamic>)? save,
  }) => MaterialApp(
    theme: neoTheme(Brightness.light),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: InvestmentsPage(
            ledger: ledger,
            hideAmounts: hidden,
            referenceMonth: '2026-12',
            onSave: save ?? (_) async {},
          ),
        ),
      ),
    ),
  );
  Map<String, dynamic> note() => {
    'id': 'synthetic-note',
    'type': 'summary',
    'institution': 'Banco Exemplo',
    'operationDate': '2026-12-01',
    'settlementDate': '2026-12-03',
    'settlementCents': -1234,
    'papers': ['ABCD3F'],
    'partial': true,
  };

  testWidgets(
    'notes display partial evidence and keep net separate from holdings',
    (tester) async {
      await tester.pumpWidget(
        host({
          'entries': [],
          'investmentNotes': [note()],
        }),
      );
      await tester.tap(find.text('Notas'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Resumo de operações'),
        250,
        scrollable: vertical.last,
      );
      expect(find.text('Papéis: ABCD3F'), findsOneWidget);
      expect(find.textContaining('Resumo parcial.'), findsOneWidget);
      expect(find.textContaining('Líquido da nota:'), findsOneWidget);
      expect(find.text('Quantidade'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'fractional ticker notes appear in asset evidence without changing quantity',
    (tester) async {
      final ledger = saveInvestmentSnapshots(
        {
          'entries': [],
          'investmentNotes': [note()],
        },
        [
          const InvestmentDraft(
            ticker: 'ABCD3',
            institution: 'Banco Exemplo',
            capturedAt: '2026-12-01',
            currentValueCents: 10000,
            quantityMicros: 2000000,
          ),
        ],
        reviewed: true,
      );
      await tester.pumpWidget(host(ledger, hidden: true));
      await tester.ensureVisible(find.byType(InvestmentBars));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ABCD3 • Banco Exemplo'));
      await tester.pumpAndSettle();
      expect(find.text('Notas relacionadas'), findsOneWidget);
      expect(find.text('Papéis: ABCD3F'), findsOneWidget);
      expect(find.textContaining('12,34'), findsNothing);
      expect(
        investmentRecords(
          ledger,
          'investmentSnapshots',
        ).single['quantityMicros'],
        2000000,
      );
    },
  );

  testWidgets('manual summary saves notes only after explicit review', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    await tester.pumpWidget(
      host(
        {'entries': []},
        save: (data) async {
          saved = data;
        },
      ),
    );
    await tester.tap(find.text('Notas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar resumo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Editar resumo'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Instituição'),
      'Banco Exemplo',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Data do pregão (AAAA-MM-DD)'),
      '2026-12-01',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Data da liquidação (AAAA-MM-DD)'),
      '2026-12-03',
    );
    final net = find.widgetWithText(
      TextField,
      'Líquido da nota (R\$; sinal conforme documento)',
    );
    await tester.ensureVisible(net);
    await tester.pumpAndSettle();
    await tester.enterText(net, '-12,34');
    final papers = find.widgetWithText(
      TextField,
      'Papéis informados (separados por vírgula)',
    );
    await tester.ensureVisible(papers);
    await tester.pumpAndSettle();
    await tester.enterText(papers, 'ABCD3F');
    final done = find.text('Concluir resumo');
    await tester.scrollUntilVisible(done, 250, scrollable: vertical.last);
    await tester.tap(done);
    await tester.pumpAndSettle();
    final confirmation = find.text(
      'Conferi a instituição, as datas, o líquido e os papéis disponíveis',
    );
    await tester.scrollUntilVisible(
      confirmation,
      250,
      scrollable: vertical.last,
    );
    expect(saved, isNull);
    await tester.tap(confirmation);
    await tester.pump();
    final save = find.text('Salvar notas revisadas');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved, isNotNull);
    expect(
      investmentRecords(saved!, 'investmentNotes').single['settlementCents'],
      -1234,
    );
    expect(investmentRecords(saved!, 'investmentSnapshots'), isEmpty);
    expect(saved!['entries'], isEmpty);
  });
  testWidgets('failed note image stays editable beside recognized summaries', (
    tester,
  ) async {
    const channel = MethodChannel('gastos/investments');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) async => [
            {
              'name': 'synthetic-note.png',
              'text':
                  'Bovespa\nData da operação 01/12/2026\nData da liquidação 03/12/2026\nValor da liquidação -12,34\nPapéis ABCD3F',
            },
            {
              'name': 'synthetic-unreadable.png',
              'text': '',
              'error': 'Imagem inválida. Preencha manualmente.',
            },
          ],
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await tester.pumpWidget(host({'entries': []}));
    await tester.tap(find.text('Notas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importar notas (prints)'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar notas'), findsOneWidget);
    expect(find.text('Papéis: ABCD3F'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Imagem inválida. Preencha manualmente.'),
      250,
      scrollable: vertical.last,
    );
    expect(find.text('Imagem inválida. Preencha manualmente.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
  });
}
