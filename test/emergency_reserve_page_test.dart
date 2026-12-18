import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/design_system.dart';
import 'package:gestao_gastos/emergency_reserve_page.dart';

Widget host(
  Map<String, dynamic> data, {
  bool hidden = false,
  VoidCallback? add,
  void Function(Map<String, dynamic>)? edit,
}) => MaterialApp(
  theme: neoTheme(Brightness.light),
  home: Scaffold(
    body: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: EmergencyReservePage(
          ledger: data,
          hideAmounts: hidden,
          referenceMonth: '2026-12',
          onAddMovement: add,
          onEditMovement: edit,
        ),
      ),
    ),
  ),
);

void main() {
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
        add: () {
          added = 'reserve';
        },
        edit: (entry) {
          edited = entry;
        },
      ),
    );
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
  testWidgets('privacy hides reserve totals and movement values', (
    tester,
  ) async {
    await tester.pumpWidget(
      host({
        'entries': [
          {
            'id': 'private',
            'description': 'Aporte na Caixinha',
            'date': '2026-12-01',
            'kind': 'expense',
            'amount': 123456,
            'status': 'settled',
            'investmentGroup': 'reserve',
            'investmentKind': 'contribution',
          },
        ],
      }, hidden: true),
    );
    expect(find.textContaining('1.234,56'), findsNothing);
    expect(find.textContaining('••••'), findsWidgets);
    expect(find.text('Importar prints'), findsNothing);
    expect(find.text('Carteira'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
