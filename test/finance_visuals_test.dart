import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/finance_visuals.dart';

Widget _host(Widget child) => MaterialApp(
  theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
  darkTheme: ThemeData.dark(),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

const _ledger = <String, dynamic>{
  'entries': [
    {
      'id': 'income-paid',
      'kind': 'income',
      'amount': 20000,
      'status': 'settled',
      'date': '2026-04-02',
    },
    {
      'id': 'expense-paid',
      'kind': 'expense',
      'amount': 3500,
      'status': 'settled',
      'date': '2026-04-04',
      'category': 'Mercado',
    },
    {
      'id': 'income-pending',
      'kind': 'income',
      'amount': 99999,
      'status': 'pending',
      'date': '2026-04-10',
    },
    {
      'id': 'expense-pending',
      'kind': 'expense',
      'amount': 88888,
      'status': 'pending',
      'date': '2026-04-12',
    },
  ],
  'payments': [
    {'cardId': 'card-a', 'amount': 2000, 'date': '2026-04-09'},
    {'cardId': 'card-a', 'amount': 99000, 'date': '2026-05-01'},
  ],
};

void main() {
  testWidgets(
    'cash chart totals only settled entries and paid bills in month',
    (tester) async {
      await tester.pumpWidget(
        _host(
          const YieldChart(
            ledger: _ledger,
            month: '2026-04',
            hideAmounts: false,
          ),
        ),
      );

      expect(find.text('Evolução do caixa'), findsOneWidget);
      expect(find.text('R\$ 200,00'), findsOneWidget);
      expect(find.text('R\$ 55,00'), findsOneWidget);
      expect(find.textContaining('999,99'), findsNothing);
      expect(find.textContaining('888,88'), findsNothing);
    },
  );

  testWidgets('cash chart reports the real empty state when nothing settled', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const YieldChart(
          ledger: {
            'entries': [
              {
                'id': 'pending',
                'kind': 'income',
                'amount': 1234,
                'status': 'pending',
                'date': '2026-04-10',
              },
            ],
            'payments': <dynamic>[],
          },
          month: '2026-04',
          hideAmounts: false,
        ),
      ),
    );

    expect(find.text('Sem movimentações pagas neste mês'), findsOneWidget);
    expect(find.text('Entradas'), findsNothing);
  });

  testWidgets('privacy masks cash and category values and semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        const Column(
          children: [
            YieldChart(ledger: _ledger, month: '2026-04', hideAmounts: true),
            CategoryDonut(
              categories: {'Mercado': 3500, 'Transporte': 1500},
              hideAmounts: true,
            ),
          ],
        ),
      ),
    );

    expect(find.textContaining('R\$'), findsNothing);
    expect(find.text('••••••'), findsNWidgets(2));
    expect(find.text('••••'), findsNWidgets(5));
    expect(
      find.bySemanticsLabel(
        RegExp('Evolução do caixa.*Valores ocultos', dotAll: true),
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('donut groups categories after the fifth and lists shares', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const CategoryDonut(
          categories: {
            'Moradia': 6000,
            'Mercado': 5000,
            'Transporte': 4000,
            'Saúde': 3000,
            'Lazer': 2000,
            'Assinaturas': 1000,
            'Outros extras': 500,
            'Sem valor': 0,
          },
          hideAmounts: false,
        ),
      ),
    );

    expect(find.text('Moradia'), findsOneWidget);
    expect(find.text('Lazer'), findsOneWidget);
    expect(find.text('Outras categorias'), findsOneWidget);
    expect(find.text('Assinaturas'), findsNothing);
    expect(find.text('Sem valor'), findsNothing);
    expect(find.textContaining('R\$ 15,00'), findsOneWidget);
  });

  testWidgets('category totals preserve cents above a thousand reais', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _host(
        const CategoryDonut(
          categories: {'Moradia': 120740},
          hideAmounts: false,
        ),
      ),
    );

    expect(find.text('R\$ 1.207,40'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'empty category data is explicit and narrow charts do not overflow',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 740));
      await tester.pumpWidget(
        _host(
          const Column(
            children: [
              YieldChart(ledger: _ledger, month: '2026-04', hideAmounts: false),
              CategoryDonut(
                categories: {'Transporte': -10},
                hideAmounts: false,
              ),
            ],
          ),
        ),
      );

      expect(
        find.text('Sem gastos categorizados neste período'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.binding.setSurfaceSize(null);
    },
  );
}
