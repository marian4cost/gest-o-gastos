import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/design_system.dart';
import 'package:gestao_gastos/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  for (final isPdf in [false, true]) {
    testWidgets('saves only reviewed movements from ${isPdf ? 'PDF' : 'CSV'}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(480, 1050));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final prefs = SharedPreferencesAsync();
      const documents = MethodChannel('gastos/documentos');
      const updates = MethodChannel('gastos/updates');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(updates, (_) async => null);
      messenger.setMockMethodCallHandler(documents, (call) async {
        expect(call.method, 'openStatement');
        if (isPdf) {
          return {
            'name': 'extrato-teste.pdf',
            'pdfText':
                'Data      Descrição        Valor\n'
                '05/11/2026 Salário QA +1.000,00\n'
                '06/11/2026 Mercado QA -40,00\n'
                '07/11/2026 Farmácia QA -22,00\n',
          };
        }
        return {
          'name': 'extrato-teste.csv',
          'bytes': Uint8List.fromList(
            utf8.encode(
              'Data;Descrição;Valor\n05/11/2026;Salário QA;1000,00\n'
              '06/11/2026;Mercado QA;-40,00\n07/11/2026;Farmácia QA;-22,00\n',
            ),
          ),
        };
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(documents, null);
        messenger.setMockMethodCallHandler(updates, null);
      });

      Future<void> waitFor(bool Function() done) async {
        for (var i = 0; i < 40 && !done(); i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(done(), isTrue);
      }

      await tester.pumpWidget(const ExpensesApp());
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(NeoNavigation),
          matching: find.text('Perfil'),
        ),
      );
      await tester.pumpAndSettle();
      await _scrollUntilVisible(tester, 'Extratos');
      await tester.ensureVisible(find.text('Extratos').last);
      await tester.tap(find.text('Extratos').hitTestable().last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Importar extrato'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('Escolher extrato')));
      await waitFor(
        () => find.text('Escolha conta ou fatura').evaluate().isNotEmpty,
      );
      await tester.tap(find.byType(DropdownButtonFormField<bool>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conta bancária').hitTestable().last);
      await waitFor(
        () => find.textContaining('Farmácia QA').evaluate().isNotEmpty,
      );
      expect(
        find.textContaining(
          '${isPdf ? 'PDF' : 'CSV'} sem conta identificada; confirme possíveis duplicidades de outros extratos.',
        ),
        findsNWidgets(3),
      );
      expect(await prefs.getString('gastos.ledger.v2'), isNull);
      expect(find.textContaining('3 selecionado(s)'), findsOneWidget);

      await tester.ensureVisible(find.textContaining('Farmácia QA'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Farmácia QA').hitTestable());
      await tester.pump();
      expect(find.textContaining('2 selecionado(s)'), findsOneWidget);
      await tester.tap(find.text('Confirmar importação'));
      await waitFor(
        () => find.text('2 lançamento(s) importado(s).').evaluate().isNotEmpty,
      );
      final stored =
          jsonDecode((await prefs.getString('gastos.ledger.v2'))!) as Map;
      final entries = (stored['entries'] as List).cast<Map>();
      expect(entries.map((entry) => entry['kind']), ['income', 'expense']);
      expect(entries.map((entry) => entry['amount']), [100000, 4000]);
      expect(find.textContaining('0 selecionado(s)'), findsOneWidget);
    });
  }
}

Future<void> _scrollUntilVisible(WidgetTester tester, String text) async {
  final target = find.text(text);
  for (var attempt = 0; attempt < 10; attempt++) {
    if (target.hitTestable().evaluate().isNotEmpty) return;
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(target.last);
  expect(target.hitTestable(), findsWidgets);
}
