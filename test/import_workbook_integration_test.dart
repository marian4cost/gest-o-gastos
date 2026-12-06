import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/design_system.dart';
import 'package:gestao_gastos/finance.dart';
import 'package:gestao_gastos/import_plan.dart';
import 'package:gestao_gastos/main.dart';
import 'package:gestao_gastos/sheet_reader.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  testWidgets('opens the native XLSX result in a preview before saving', (
    tester,
  ) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final prefs = SharedPreferencesAsync();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const picker = MethodChannel('gastos/documentos');
    const updater = MethodChannel('gastos/updates');
    messenger.setMockMethodCallHandler(updater, (_) async => null);
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'openWorkbook');
      return _workbook();
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(picker, null);
      messenger.setMockMethodCallHandler(updater, null);
    });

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
    await tester.tap(find.widgetWithText(ChoiceChip, 'Histórico'));
    await tester.pumpAndSettle();

    Future<void> waitFor(bool Function() done) async {
      for (var attempt = 0; attempt < 40 && !done(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue);
    }

    final importButton = find.text('Importar planilha XLSX');
    bool canImport() =>
        importButton.evaluate().isNotEmpty &&
        importButton.hitTestable().evaluate().isNotEmpty;
    final preview = find.text('Prévia da importação');
    final confirm = find.widgetWithText(FilledButton, 'Confirmar importação');
    bool returnedToLedger() => preview.evaluate().isEmpty && canImport();

    Future<void> openPreview() async {
      await tester.ensureVisible(importButton);
      await tester.runAsync(() => tester.tap(importButton));
      await waitFor(() => confirm.hitTestable().evaluate().isNotEmpty);
      expect(preview, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
    }

    await openPreview();
    expect(await prefs.getString('gastos.ledger.v2'), isNull);
    await tester.binding.handlePopRoute();
    await waitFor(returnedToLedger);
    expect(await prefs.getString('gastos.ledger.v2'), isNull);

    await openPreview();
    await tester.tap(confirm);
    await waitFor(
      () => find
          .text('Importação confirmada. Confira os lançamentos e as faturas.')
          .evaluate()
          .isNotEmpty,
    );
    final saved =
        jsonDecode((await prefs.getString('gastos.ledger.v2'))!) as Map;
    expect(saved['purchases'], hasLength(1));
    expect(saved['payments'], hasLength(1));
  });

  test(
    'reads, previews, imports and reconciles a workbook without duplicates',
    () {
      final rows = readWorkbook(_workbook());
      final emptyState = {
        'cards': <dynamic>[],
        'entries': <dynamic>[],
        'purchases': <dynamic>[],
        'payments': <dynamic>[],
      };
      final plan = planImport(rows, emptyState);

      final purchase = plan.items.singleWhere(
        (item) => item.kind == 'purchase',
      );
      expect(purchase.selectable, isTrue);
      expect(purchase.record!['amount'], 10001);
      expect(purchase.record!['count'], 3);
      expect(purchase.record!['firstMonth'], '2026-12');
      expect(purchase.detail, contains('33,34'));
      expect(purchase.detail, contains('33,33'));

      final payment = plan.items.singleWhere(
        (item) => item.kind == 'payment' && item.selectable,
      );
      expect(payment.record!['amount'], 3000);
      expect(payment.record!['month'], '2026-12');

      final ambiguousPayment = plan.items.singleWhere(
        (item) => item.kind == 'payment' && !item.selectable,
      );
      expect(ambiguousPayment.record, isNull);
      expect(ambiguousPayment.detail, contains('associe o cartão'));

      final normalExpense = plan.items.singleWhere(
        (item) => item.title.contains('Internet'),
      );
      expect(normalExpense.kind, 'expense');
      expect(normalExpense.selectable, isTrue);

      final selected = {
        for (final item in plan.items)
          if (item.selectable && item.selectedByDefault) item.id,
      };
      final imported = plan.apply(selected);

      expect((imported['cards'] as List), hasLength(1));
      expect((imported['purchases'] as List), hasLength(1));
      expect((imported['payments'] as List), hasLength(1));
      expect((imported['entries'] as List), hasLength(2));
      expect(
        (imported['entries'] as List).any(
          (entry) =>
              (entry as Map)['description'].toString().contains('fatura'),
        ),
        isFalse,
      );

      final december = monthSummary(imported, '2026-12');
      expect(december.income, 200000);
      expect(december.expenses, 4134);
      expect(december.cashIn, 200000);
      expect(december.cashOut, 3800);
      expect(december.categories['Educação'], 3334);
      expect(december.categories['Moradia'], 800);

      final january = monthSummary(imported, '2027-01');
      final february = monthSummary(imported, '2027-02');
      expect(january.expenses, 3334);
      expect(february.expenses, 3333);

      final repeatedPlan = planImport(rows, imported);
      final repeated = repeatedPlan.apply({
        for (final item in repeatedPlan.items)
          if (item.selectable && item.selectedByDefault) item.id,
      });
      expect((repeated['cards'] as List), hasLength(1));
      expect((repeated['purchases'] as List), hasLength(1));
      expect((repeated['payments'] as List), hasLength(1));
      expect((repeated['entries'] as List), hasLength(2));
      expect(monthSummary(repeated, '2026-12').expenses, december.expenses);
      expect(monthSummary(repeated, '2026-12').cashOut, december.cashOut);
    },
  );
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

Uint8List _workbook() {
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'xl/workbook.xml',
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
            '<sheets><sheet name="Dezembro 2026" sheetId="1" r:id="rId1"/>'
            '<sheet name="Cartão de Crédito" sheetId="2" r:id="rId2"/></sheets></workbook>',
      ),
    )
    ..addFile(
      ArchiveFile.string(
        'xl/_rels/workbook.xml.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/>'
            '<Relationship Id="rId2" Type="worksheet" Target="worksheets/sheet2.xml"/>'
            '</Relationships>',
      ),
    )
    ..addFile(
      ArchiveFile.string(
        'xl/worksheets/sheet1.xml',
        _worksheet([
          ['ENTRADAS / RECEITAS'],
          [
            'Data',
            'Tipo',
            'Modo',
            'Fonte / Pagador',
            'Descrição',
            'Status',
            'Valor',
          ],
          [
            '2026-12-01',
            'Salário',
            'Pix',
            'Empresa QA',
            'Salário QA',
            'Recebido',
            '2.000,00',
          ],
          ['SAÍDAS / DESPESAS'],
          [
            'Data',
            'Tipo',
            'Mensalmente?',
            'Modo',
            'Categoria',
            'Descrição',
            'Valor',
          ],
          [
            '2026-12-03',
            'Fixa',
            'Não',
            'Pix',
            'Moradia',
            'Internet QA',
            '8,00',
          ],
          [
            '2026-12-04',
            'Variável',
            'Não',
            'Pix',
            'Outros',
            'Pagamento fatura Cartão QA dezembro 2026',
            '30,00',
          ],
          [
            '2026-12-04',
            'Variável',
            'Não',
            'Pix',
            'Outros',
            'fatura do cartão - outubro',
            '50,00',
          ],
        ]),
      ),
    )
    ..addFile(
      ArchiveFile.string(
        'xl/worksheets/sheet2.xml',
        _worksheet([
          [
            'Data da Compra',
            'Cartão Utilizado',
            'Descrição / Estabelecimento',
            'Categoria',
            'Valor Total (R\$)',
            'Parcelado?',
            'Parcela',
            'Valor Parcela Mês (R\$)',
            'Mês Fatura',
            'Status da Fatura',
          ],
          [
            '2026-11-10',
            'Cartão QA',
            'Curso QA',
            'Educação',
            '100,01',
            'Sim',
            '1/3',
            '33,34',
            '12/2026',
            'Aberta',
          ],
          [
            '2026-11-10',
            'Cartão QA',
            'Curso QA',
            'Educação',
            '100,01',
            'Sim',
            '2/3',
            '33,34',
            '01/2027',
            'Aberta',
          ],
          [
            '2026-11-10',
            'Cartão QA',
            'Curso QA',
            'Educação',
            '100,01',
            'Sim',
            '3/3',
            '33,33',
            '02/2027',
            'Aberta',
          ],
          [],
          [
            'Cartão / Banco',
            'Limite Total',
            'Fatura Atual',
            'Limite Disponível',
          ],
          ['Cartão QA', '1.000,00', '33,34', '966,66'],
        ]),
      ),
    );

  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) {
    throw StateError('Não foi possível criar o XLSX sintético de teste.');
  }
  return Uint8List.fromList(encoded);
}

String _worksheet(List<List<String>> rows) {
  final result = StringBuffer(
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
  );
  for (var rowIndex = 0; rowIndex < rows.length; rowIndex++) {
    final row = rows[rowIndex];
    result.write('<row r="${rowIndex + 1}">');
    for (var column = 0; column < row.length; column++) {
      final value = row[column];
      if (value.isEmpty) continue;
      result.write(
        '<c r="${_cellRef(column, rowIndex + 1)}" t="inlineStr"><is><t>',
      );
      result.write(_xml(value));
      result.write('</t></is></c>');
    }
    result.write('</row>');
  }
  result.write('</sheetData></worksheet>');
  return result.toString();
}

String _cellRef(int column, int row) {
  var number = column + 1;
  var letters = '';
  while (number > 0) {
    final remainder = (number - 1) % 26;
    letters = String.fromCharCode(65 + remainder) + letters;
    number = (number - 1) ~/ 26;
  }
  return '$letters$row';
}

String _xml(String value) => const HtmlEscape().convert(value);
