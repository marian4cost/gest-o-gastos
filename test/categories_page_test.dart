import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/categories_page.dart';

void main() {
  testWidgets(
    'empty custom category persists and failed save shows retry feedback',
    (tester) async {
      Map<String, dynamic>? saved;
      var fail = false;
      await tester.pumpWidget(
        MaterialApp(
          home: CategoriesPage(
            ledger: const {},
            month: '2026-11',
            hideAmounts: true,
            onSave: (ledger) async {
              if (fail) throw StateError('offline');
              saved = ledger;
            },
          ),
        ),
      );
      await tester.tap(find.widgetWithText(OutlinedButton, 'Nova categoria'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Viagens');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      expect((saved!['categories'] as List).single['name'], 'Viagens');
      expect(find.text('Viagens'), findsOneWidget);
      expect(find.text('R\$ ••••'), findsWidgets);
      fail = true;
      await tester.tap(find.widgetWithText(OutlinedButton, 'Nova categoria'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Presentes');
      await tester.tap(find.text('Criar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Não foi possível salvar'), findsOneWidget);
      expect(find.text('Presentes'), findsNothing);
      expect((saved!['categories'] as List).length, 1);
    },
  );
}
