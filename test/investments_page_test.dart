import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/design_system.dart';
import 'package:gestao_gastos/investment_portfolio.dart';
import 'package:gestao_gastos/investments_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const position = InvestmentDraft(
    ticker: 'ABCD3',
    institution: 'Banco Exemplo',
    capturedAt: '2026-12-01',
    quantityMicros: 4000000,
    costCents: 4000,
    currentValueCents: 4800,
    quoteCents: 1200,
    resultCents: 800,
  );
  Map<String, dynamic> ledger() =>
      saveInvestmentSnapshots({'entries': []}, [position], reviewed: true);
  Widget host(
    Map<String, dynamic> data, {
    bool hidden = false,
    Future<void> Function(Map<String, dynamic>)? save,
    void Function(String)? add,
    void Function(Map<String, dynamic>)? edit,
  }) => MaterialApp(
    theme: neoTheme(Brightness.light),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: InvestmentsPage(
            ledger: data,
            hideAmounts: hidden,
            referenceMonth: '2026-12',
            onSave: save ?? (_) async {},
            onAddMovement: add,
            onEditMovement: edit,
          ),
        ),
      ),
    ),
  );

  testWidgets('bar opens dated evidence history without any purchases', (
    tester,
  ) async {
    await tester.pumpWidget(host(ledger()));
    await tester.ensureVisible(find.byType(InvestmentBars));
    await tester.tap(find.text('ABCD3 • Banco Exemplo'));
    await tester.pumpAndSettle();
    expect(find.text('ABCD3 • Histórico'), findsOneWidget);
    expect(
      find.textContaining('Desde a primeira evidência em 01/12/2026'),
      findsOneWidget,
    );
    expect(find.text('Quantidade'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Resultado informado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden amounts are absent from text and bar semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(ledger(), hidden: true));
    expect(find.textContaining('48,00'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp(r'ABCD3, Banco Exemplo, R\$ ••••')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('48,00')), findsNothing);
    await tester.ensureVisible(find.byType(InvestmentBars));
    await tester.tap(find.text('ABCD3 • Banco Exemplo'));
    await tester.pumpAndSettle();
    expect(find.text('••••'), findsOneWidget);
    expect(find.textContaining('48,00'), findsNothing);
    handle.dispose();
  });

  testWidgets('multiple prints always open a review and cancel saves nothing', (
    tester,
  ) async {
    var saved = 0;
    const channel = MethodChannel('gastos/investments');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          channel,
          (_) async => [
            {
              'name': 'synthetic-a.png',
              'text': 'ABCD3\nR\$ 40,00\nQuantidade 4',
            },
            {
              'name': 'synthetic-b.png',
              'text': 'WXYZ4\nR\$ 30,00\nQuantidade 3',
            },
          ],
        );
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await tester.pumpWidget(
      host(
        {'entries': []},
        save: (_) async {
          saved++;
        },
      ),
    );
    await tester.tap(find.text('Importar prints'));
    await tester.pumpAndSettle();
    expect(find.text('Revisar posições'), findsOneWidget);
    expect(find.text('ABCD3'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('WXYZ4'),
      300,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
    expect(find.text('WXYZ4'), findsOneWidget);
    expect(saved, 0);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(saved, 0);
  });

  testWidgets(
    'manual entry can fill absent OCR fields and requires confirmation',
    (tester) async {
      Map<String, dynamic>? saved;
      await tester.pumpWidget(
        host(
          {'entries': []},
          save: (data) async {
            saved = data;
          },
        ),
      );
      expect(find.text('Não informado'), findsOneWidget);
      await tester.tap(find.text('Adicionar posição'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Editar dados e data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar dados e data'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Código do ativo'),
        'WXYZ4',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Instituição'),
        'Banco Exemplo',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Data da posição (AAAA-MM-DD)'),
        '2026-12-02',
      );
      final value = find.widgetWithText(TextFormField, 'Valor atual (R\$)');
      await tester.ensureVisible(value);
      await tester.pumpAndSettle();
      await tester.enterText(value, '123,45');
      final done = find.text('Concluir edição');
      await tester.scrollUntilVisible(
        done,
        250,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
      await tester.tap(done);
      await tester.pumpAndSettle();
      final saveButton = find.text('Salvar posições revisadas');
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.ancestor(
                of: saveButton,
                matching: find.byType(FilledButton),
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(
        find.text('Conferi os ativos, a instituição, a data e os valores'),
      );
      await tester.pump();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
      expect(saved, isNotNull);
      expect(
        investmentRecords(
          saved!,
          'investmentSnapshots',
        ).single['currentValueCents'],
        12345,
      );
      expect(
        investmentRecords(
          saved!,
          'investmentSnapshots',
        ).single.containsKey('costCents'),
        isFalse,
      );
    },
  );

  testWidgets('reserve movements expose add and edit callbacks separately', (
    tester,
  ) async {
    String? added;
    Map<String, dynamic>? edited;
    await tester.pumpWidget(
      host(
        {
          'entries': [
            {
              'id': 'reserve-1',
              'description': 'Aporte Reserva Exemplo',
              'date': '2026-12-02',
              'kind': 'expense',
              'amount': 1234,
              'accountGroup': 'investment',
              'investmentGroup': 'reserve',
              'investmentKind': 'contribution',
              'status': 'settled',
            },
          ],
        },
        add: (group) {
          added = group;
        },
        edit: (entry) {
          edited = entry;
        },
      ),
    );
    await tester.tap(find.text('Reservas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar movimento'));
    expect(added, 'reserve');
    await tester.tap(find.text('Aporte Reserva Exemplo'));
    expect(edited?['id'], 'reserve-1');
    expect(find.text('Variação identificada nos movimentos'), findsOneWidget);
  });
  testWidgets('reserve yield expense reduces identified variation', (
    tester,
  ) async {
    await tester.pumpWidget(
      host({
        'entries': [
          {
            'id': 'a',
            'description': 'Aporte Reserva',
            'date': '2026-12-01',
            'kind': 'expense',
            'amount': 1000,
            'investmentGroup': 'reserve',
            'investmentKind': 'contribution',
            'status': 'settled',
          },
          {
            'id': 'b',
            'description': 'Resgate Reserva',
            'date': '2026-12-02',
            'kind': 'income',
            'amount': 200,
            'investmentGroup': 'reserve',
            'investmentKind': 'redemption',
            'status': 'settled',
          },
          {
            'id': 'c',
            'description': 'Rendimento Reserva',
            'date': '2026-12-03',
            'kind': 'expense',
            'amount': 100,
            'investmentGroup': 'reserve',
            'investmentKind': 'yield',
            'status': 'settled',
          },
        ],
      }),
    );
    await tester.tap(find.text('Reservas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('7,00'), findsOneWidget);
    expect(find.textContaining('9,00'), findsNothing);
  });
  testWidgets('recurring reserve honors settled overrides and edits source', (
    tester,
  ) async {
    Map<String, dynamic>? edited;
    final source = <String, dynamic>{
      'id': 'monthly',
      'description': 'Reserva mensal',
      'date': '2026-11-05',
      'kind': 'expense',
      'amount': 10000,
      'status': 'settled',
      'recurring': true,
      'investmentGroup': 'reserve',
      'investmentKind': 'contribution',
      'overrides': {
        '2026-12': {'amount': 15000, 'status': 'settled'},
        '2027-01': {'amount': 90000, 'status': 'settled'},
      },
    };
    await tester.pumpWidget(
      host({
        'entries': [source],
      }, edit: (e) => edited = e),
    );
    await tester.tap(find.text('Reservas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('250,00'), findsOneWidget);
    expect(
      find.textContaining(
        RegExp(r'Variação anterior registrada: R\$\s*100,00'),
      ),
      findsOneWidget,
    );
    expect(find.text('Reserva mensal'), findsOneWidget);
    expect(find.textContaining('05/12/2026'), findsOneWidget);
    expect(find.textContaining('05/11/2026'), findsNothing);
    await tester.ensureVisible(find.text('Reserva mensal'));
    await tester.tap(find.text('Reserva mensal'));
    expect(edited?['id'], 'monthly');
    expect(edited?['date'], '2026-11-05');
    expect(edited?['amount'], 10000);
    expect(edited?['overrides'], source['overrides']);
  });

  testWidgets('pending recurrence stays visible without increasing reserve', (
    tester,
  ) async {
    await tester.pumpWidget(
      host({
        'entries': [
          {
            'id': 'pending',
            'description': 'Aporte ainda pendente',
            'date': '2026-11-05',
            'kind': 'expense',
            'amount': 10000,
            'status': 'settled',
            'recurring': true,
            'investmentGroup': 'reserve',
            'investmentKind': 'contribution',
          },
        ],
      }),
    );
    await tester.tap(find.text('Reservas'));
    await tester.pumpAndSettle();
    expect(find.text('Aporte ainda pendente'), findsOneWidget);
    expect(
      find.textContaining('05/12/2026 • Aporte • Pendente'),
      findsOneWidget,
    );
    expect(find.textContaining('200,00'), findsNothing);
    expect(
      find.textContaining(
        RegExp(r'Variação anterior registrada: R\$\s*100,00'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('monthly general classification excludes reserve occurrence', (
    tester,
  ) async {
    await tester.pumpWidget(
      host({
        'entries': [
          {
            'id': 'excluded',
            'description': 'Reserva reclassificada',
            'date': '2026-11-05',
            'kind': 'expense',
            'amount': 10000,
            'status': 'settled',
            'recurring': true,
            'investmentGroup': 'reserve',
            'investmentKind': 'contribution',
            'overrides': {
              '2026-12': {
                'investmentClassification': 'manual',
                'accountGroup': 'general',
                'status': 'settled',
                'amount': 15000,
              },
            },
          },
        ],
      }),
    );
    await tester.tap(find.text('Reservas'));
    await tester.pumpAndSettle();
    expect(find.text('Reserva reclassificada'), findsNothing);
    expect(find.text('Nenhum movimento neste período.'), findsOneWidget);
    expect(find.textContaining('250,00'), findsNothing);
    expect(
      find.textContaining(
        RegExp(r'Variação anterior registrada: R\$\s*100,00'),
      ),
      findsOneWidget,
    );
  });
}
