import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/sheet_reader.dart';

void main() {
  test('retains useful rows with missing dates and excludes totals', () {
    final bytes = _workbookBytes();
    final rows = readWorkbook(bytes);

    expect(rows, hasLength(1));
    expect(rows.single.kind, 'expense');
    expect(rows.single.sheet, 'Janeiro 2026');
    expect(rows.single.number, 3);
    expect(rows.single.values['description'], 'Compra sem data');
    expect(rows.single.values['date'], '');
    expect(rows.single.values['amount'], '12.50');
    expect(rows.single.values['incomplete'], 'true');
    expect(rows.single.values['missing'], 'date');
  });
}

Uint8List _workbookBytes() {
  final archive = Archive()
    ..addFile(
      ArchiveFile.string(
        'xl/workbook.xml',
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
            'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
            '<sheets><sheet name="Janeiro 2026" sheetId="1" r:id="rId1"/></sheets></workbook>',
      ),
    )
    ..addFile(
      ArchiveFile.string(
        'xl/_rels/workbook.xml.rels',
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/>'
            '</Relationships>',
      ),
    )
    ..addFile(
      ArchiveFile.string(
        'xl/worksheets/sheet1.xml',
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
            '<row r="1"><c r="A1" t="inlineStr"><is><t>SAÍDAS / DESPESAS</t></is></c></row>'
            '<row r="2">'
            '<c r="B2" t="inlineStr"><is><t>Data</t></is></c>'
            '<c r="C2" t="inlineStr"><is><t>Tipo</t></is></c>'
            '<c r="D2" t="inlineStr"><is><t>Modo</t></is></c>'
            '<c r="E2" t="inlineStr"><is><t>Fonte / Pagador</t></is></c>'
            '<c r="F2" t="inlineStr"><is><t>Descrição</t></is></c>'
            '<c r="G2" t="inlineStr"><is><t>Status</t></is></c>'
            '<c r="H2" t="inlineStr"><is><t>Valor</t></is></c></row>'
            '<row r="3">'
            '<c r="C3" t="inlineStr"><is><t>variável</t></is></c>'
            '<c r="F3" t="inlineStr"><is><t>Compra sem data</t></is></c>'
            '<c r="H3"><v>12.5</v></c></row>'
            '<row r="4">'
            '<c r="F4" t="inlineStr"><is><t>Total de despesas</t></is></c>'
            '<c r="H4"><v>12.5</v></c></row>'
            '</sheetData></worksheet>',
      ),
    );
  final encoded = ZipEncoder().encode(archive);
  if (encoded == null) {
    throw StateError('Não foi possível criar o XLSX de teste.');
  }
  return Uint8List.fromList(encoded);
}
