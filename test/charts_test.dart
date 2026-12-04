import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:gestao_gastos/charts.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
  });

  testWidgets('shows a helpful empty state without transactions', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: IncomeExpenseChart(
              state: {
                'entries': [],
                'cards': [],
                'purchases': [],
                'payments': [],
              },
              month: '2026-12',
            ),
          ),
        ),
      ),
    );

    expect(find.text('Ganhos e despesas'), findsOneWidget);
    expect(find.text('Sem lançamentos neste período.'), findsOneWidget);
    expect(find.text('Ganhos'), findsOneWidget);
    expect(find.text('Despesas'), findsOneWidget);
  });

  testWidgets('announces exact values and can select a month', (tester) async {
    String? selectedMonth;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: IncomeExpenseChart(
              state: {
                'entries': [
                  {
                    'id': 'income',
                    'kind': 'income',
                    'date': '2026-10-12',
                    'amount': 200000,
                    'status': 'settled',
                  },
                  {
                    'id': 'expense',
                    'kind': 'expense',
                    'date': '2026-10-13',
                    'amount': 125000,
                    'status': 'settled',
                  },
                ],
                'cards': [],
                'purchases': [],
                'payments': [],
              },
              month: '2026-12',
              onMonthSelected: (month) => selectedMonth = month,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel(RegExp('2.000,00')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('1.250,00')), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('outubro')));
    expect(selectedMonth, '2026-10');
  });
}
