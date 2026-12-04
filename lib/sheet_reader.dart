import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class SheetRow {
  final String sheet;
  final int number;
  final String kind;
  final Map<String, String> values;

  const SheetRow(this.sheet, this.number, this.kind, this.values);
}

class _Sheet {
  final String name;
  final String path;
  const _Sheet(this.name, this.path);
}

class _Cell {
  final int column;
  final String value;
  final String format;
  const _Cell(this.column, this.value, [this.format = '']);
}

const _months = <String, String>{
  'janeiro': '01',
  'jan': '01',
  'fevereiro': '02',
  'fev': '02',
  'marco': '03',
  'mar': '03',
  'abril': '04',
  'abr': '04',
  'maio': '05',
  'mai': '05',
  'junho': '06',
  'jun': '06',
  'julho': '07',
  'jul': '07',
  'agosto': '08',
  'ago': '08',
  'setembro': '09',
  'set': '09',
  'outubro': '10',
  'out': '10',
  'novembro': '11',
  'nov': '11',
  'dezembro': '12',
  'dez': '12',
};

/// Reads the actual monthly and credit-card sheets from a Google Sheets XLSX
/// export. Rows remain separate so an import preview can detect duplicates.
List<SheetRow> readWorkbook(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  if (archive.files.length > 2000 ||
      archive.files.fold<int>(0, (total, file) => total + file.size) >
          80 * 1024 * 1024) {
    throw const FormatException(
      'A planilha excede o limite seguro de tamanho para importação.',
    );
  }
  final files = <String, ArchiveFile>{};
  for (final file in archive.files) {
    if (file.isFile) files[file.name] = file;
  }

  String? read(String path) {
    final file = files[path];
    if (file == null) return null;
    return utf8.decode(file.content as List<int>, allowMalformed: true);
  }

  final workbook = read('xl/workbook.xml');
  if (workbook == null) return const [];
  final shared = _sharedStrings(read('xl/sharedStrings.xml'));
  final formats = _formats(read('xl/styles.xml'));
  final rels = _relationships(read('xl/_rels/workbook.xml.rels'));
  final result = <SheetRow>[];

  for (final sheet in _sheets(workbook, rels)) {
    final title = _normal(sheet.name);
    if (title.contains('modelo') ||
        title.contains('template') ||
        title.contains('investimento') ||
        title.contains('provento') ||
        title.contains('carteira atual')) {
      continue;
    }
    final source = read(sheet.path);
    if (source == null) continue;
    final rows = _rows(source, shared, formats);
    if (title.contains('cartao') || title.contains('credito')) {
      result.addAll(_creditRows(sheet.name, rows));
    } else if (_monthFromName(sheet.name) != null) {
      result.addAll(_monthlyRows(sheet.name, rows));
    }
  }
  return result;
}

List<String> _sharedStrings(String? source) {
  if (source == null) return const [];
  return XmlDocument.parse(source).descendants
      .whereType<XmlElement>()
      .where((element) => element.name.local == 'si')
      .map(
        (element) => element.descendants
            .whereType<XmlElement>()
            .where((part) => part.name.local == 't')
            .map((part) => part.innerText)
            .join(),
      )
      .toList();
}

Map<String, String> _relationships(String? source) {
  if (source == null) return const {};
  final result = <String, String>{};
  for (final element in XmlDocument.parse(
    source,
  ).descendants.whereType<XmlElement>()) {
    if (element.name.local != 'Relationship') continue;
    final id = element.getAttribute('Id');
    final target = element.getAttribute('Target') ?? '';
    if (id == null || target.isEmpty) continue;
    result[id] = target.startsWith('/')
        ? target.substring(1)
        : target.startsWith('xl/')
        ? target
        : 'xl/$target';
  }
  return result;
}

List<_Sheet> _sheets(String source, Map<String, String> relations) {
  final result = <_Sheet>[];
  for (final element in XmlDocument.parse(
    source,
  ).descendants.whereType<XmlElement>()) {
    if (element.name.local != 'sheet') continue;
    final name = element.getAttribute('name') ?? '';
    final id = element.attributes
        .where((attribute) => attribute.name.local == 'id')
        .map((attribute) => attribute.value)
        .firstOrNull;
    final path = id == null ? null : relations[id];
    if (name.isNotEmpty && path != null) result.add(_Sheet(name, path));
  }
  return result;
}

Map<int, String> _formats(String? source) {
  if (source == null) return const {};
  final document = XmlDocument.parse(source);
  final custom = <int, String>{};
  for (final element in document.descendants.whereType<XmlElement>()) {
    if (element.name.local != 'numFmt') continue;
    final id = int.tryParse(element.getAttribute('numFmtId') ?? '');
    if (id != null) custom[id] = element.getAttribute('formatCode') ?? '';
  }
  const builtinDates = <int, String>{
    14: 'm/d/yy',
    15: 'd-mmm-yy',
    16: 'd-mmm',
    17: 'mmm-yy',
    18: 'h:mm AM/PM',
    19: 'h:mm:ss AM/PM',
    20: 'h:mm',
    21: 'h:mm:ss',
    22: 'm/d/yy h:mm',
  };
  final styleIds = <int>[];
  for (final element in document.descendants.whereType<XmlElement>()) {
    if (element.name.local == 'cellXfs') {
      for (final child in element.children.whereType<XmlElement>()) {
        if (child.name.local == 'xf') {
          styleIds.add(int.tryParse(child.getAttribute('numFmtId') ?? '') ?? 0);
        }
      }
      break;
    }
  }
  return {
    for (var index = 0; index < styleIds.length; index++)
      index: custom[styleIds[index]] ?? builtinDates[styleIds[index]] ?? '',
  };
}

List<List<_Cell>> _rows(
  String source,
  List<String> shared,
  Map<int, String> formats,
) {
  final result = <List<_Cell>>[];
  for (final row in XmlDocument.parse(
    source,
  ).descendants.whereType<XmlElement>()) {
    if (row.name.local != 'row') continue;
    final cells = <_Cell>[];
    for (final cell in row.children.whereType<XmlElement>()) {
      if (cell.name.local != 'c') continue;
      final ref = cell.getAttribute('r') ?? '';
      final column = _column(ref);
      if (column < 0) continue;
      final type = cell.getAttribute('t') ?? '';
      final styleIndex = int.tryParse(cell.getAttribute('s') ?? '0') ?? 0;
      final format = formats[styleIndex] ?? '';
      final value =
          cell.children
              .whereType<XmlElement>()
              .where((node) => node.name.local == 'v')
              .map((node) => node.innerText)
              .firstOrNull ??
          '';
      var text = value;
      if (type == 's') {
        final index = int.tryParse(value);
        text = index != null && index >= 0 && index < shared.length
            ? shared[index]
            : '';
      } else if (type == 'inlineStr') {
        text = cell.descendants
            .whereType<XmlElement>()
            .where((node) => node.name.local == 't')
            .map((node) => node.innerText)
            .join();
      } else if (type == 'd' && value.isNotEmpty) {
        text = _date(value);
      } else if (format.isNotEmpty &&
          double.tryParse(value) != null &&
          (format.contains('d') || format.contains('m'))) {
        text = _date(value);
      }
      cells.add(_Cell(column, text.trim(), format));
    }
    result.add(cells);
  }
  return result;
}

int _column(String ref) {
  final letters = RegExp(r'^[A-Z]+').firstMatch(ref.toUpperCase())?.group(0);
  if (letters == null) return -1;
  var number = 0;
  for (final code in letters.codeUnits) {
    number = number * 26 + code - 64;
  }
  return number - 1;
}

List<SheetRow> _monthlyRows(String name, List<List<_Cell>> rows) {
  final result = <SheetRow>[];
  var section = '';
  for (var headerIndex = 0; headerIndex < rows.length; headerIndex++) {
    final cells = _map(rows[headerIndex]);
    final text = cells.values.map(_normal).join(' ');
    if (text.contains('entradas') || text.contains('receitas')) {
      section = 'income';
    }
    if (text.contains('saidas') || text.contains('despesas')) {
      section = 'expense';
    }
    final columns = _columns(cells);
    if (![
      'date',
      'type',
      'method',
      'description',
      'amount',
    ].every(columns.containsKey)) {
      continue;
    }

    for (var index = headerIndex + 1; index < rows.length; index++) {
      final row = _map(rows[index]);
      if (_isHeader(row)) break;
      final values = _extract(row, columns);
      final date = _date(values['date'] ?? '');
      final description = (values['description'] ?? '').trim();
      final amount = _amount(values['amount'] ?? '');
      if (_isSummary(description) ||
          description.isEmpty ||
          (date.isEmpty && amount.isEmpty) ||
          amount == '0.00') {
        continue;
      }
      final missing = <String>[
        if (date.isEmpty) 'date',
        if (amount.isEmpty) 'amount',
      ];
      final type = _normal(values['type'] ?? '');
      final kind = section.isNotEmpty
          ? section
          : columns.containsKey('party') ||
                type.contains('receita') ||
                type.contains('entrada') ||
                type.contains('renda')
          ? 'income'
          : 'expense';
      result.add(
        SheetRow(name, index + 1, kind, {
          ...values,
          'date': date,
          'description': description,
          'amount': amount,
          'status': kind == 'expense' && !columns.containsKey('status')
              ? 'settled'
              : _status(values['status'] ?? ''),
          'recurring': _recurring(values['recurring'] ?? ''),
          if (missing.isNotEmpty) 'incomplete': 'true',
          if (missing.isNotEmpty) 'missing': missing.join(','),
        }),
      );
    }
  }
  return result;
}

bool _isSummary(String description) {
  final value = _normal(description);
  return value.startsWith('total ') ||
      value.startsWith('total de ') ||
      value.startsWith('subtotal');
}

List<SheetRow> _creditRows(String name, List<List<_Cell>> rows) {
  final result = <SheetRow>[];
  for (var headerIndex = 0; headerIndex < rows.length; headerIndex++) {
    final row = _map(rows[headerIndex]);
    final header = row.values.map(_normal).join(' ');
    final columns = _columns(row);
    if (header.contains('data da compra') &&
        header.contains('cartao') &&
        (header.contains('valor total') || header.contains('valor parcela'))) {
      for (var index = headerIndex + 1; index < rows.length; index++) {
        final values = _map(rows[index]);
        if (_isHeader(values)) break;
        final raw = _extract(values, columns);
        final date = _date(raw['date'] ?? '');
        final description = (raw['description'] ?? '').trim();
        final card = (raw['card'] ?? '').trim();
        final total = _amount(raw['amount'] ?? '');
        if (date.isEmpty ||
            description.isEmpty ||
            card.isEmpty ||
            total.isEmpty) {
          continue;
        }

        // Google Sheets can coerce "1/1" into a date cell formatted d/m.
        // Its serial and number format identify that representation.
        var part = (raw['part'] ?? '').trim();
        var fraction = RegExp(r'^(\d+)\s*[/.-]\s*(\d+)$').firstMatch(part);
        if (fraction == null && columns['part'] != null) {
          final originalCell = rows[index]
              .where((cell) => cell.column == columns['part'])
              .firstOrNull;
          final sourceDate = _dateCell(rows[index], columns['part']!);
          if (sourceDate != null) {
            part = sourceDate;
          } else if (originalCell != null &&
              !RegExp(r'^\d{4}-\d{1,2}-\d{1,2}$').hasMatch(part)) {
            part = originalCell.value;
          }
          fraction = RegExp(r'^(\d+)\s*[/.-]\s*(\d+)$').firstMatch(part);
        }
        final count =
            int.tryParse(raw['count'] ?? '') ??
            (fraction == null ? 1 : int.tryParse(fraction.group(2)!) ?? 1);
        final firstMonth =
            _month(raw['firstMonth'] ?? '') ?? _monthFromName(name) ?? '';
        result.add(
          SheetRow(name, index + 1, 'purchase', {
            ...raw,
            'date': date,
            'description': description,
            'card': card,
            'amount': total,
            'count': count.toString(),
            if (fraction != null) 'part': fraction.group(0)!,
            'category': raw['category'] ?? '',
            'firstMonth': firstMonth,
            if (raw['partAmount'] != null)
              'partAmount': _amount(raw['partAmount']!),
          }),
        );
      }
      continue;
    }

    if (columns.containsKey('card') && columns.containsKey('limit')) {
      for (var index = headerIndex + 1; index < rows.length; index++) {
        final values = _map(rows[index]);
        if (_isHeader(values)) break;
        final raw = _extract(values, columns);
        final card = (raw['card'] ?? '').trim();
        final limit = _amount(raw['limit'] ?? '');
        if (card.isEmpty ||
            _normal(card).startsWith('total ') ||
            _normal(card) == 'total geral' ||
            limit.isEmpty) {
          continue;
        }
        result.add(
          SheetRow(name, index + 1, 'card', {'card': card, 'limit': limit}),
        );
      }
    }
  }
  return result;
}

String? _dateCell(List<_Cell> row, int column) {
  final cell = row.where((item) => item.column == column).firstOrNull;
  if (cell == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(cell.value);
  if (match == null) return null;
  final year = match.group(1)!;
  final month = match.group(2)!.padLeft(2, '0');
  final day = match.group(3)!.padLeft(2, '0');
  if (cell.format.contains('d/m')) {
    return '${int.parse(day)}/${int.parse(month)}';
  }
  if (cell.format.contains('m/d')) {
    return '${int.parse(month)}/${int.parse(day)}';
  }
  if (month == '01' && day == '01' && year.isNotEmpty) return '1/1';
  return null;
}

Map<int, String> _map(List<_Cell> cells) => {
  for (final cell in cells) cell.column: cell.value,
};

Map<String, int> _columns(Map<int, String> cells) {
  final result = <String, int>{};
  for (final entry in cells.entries) {
    final text = _normal(entry.value);
    void match(String name, List<String> options) {
      if (options.any(text.contains)) result.putIfAbsent(name, () => entry.key);
    }

    match('date', ['data da compra', 'data', 'date']);
    match('type', ['tipo', 'type']);
    match('method', ['modo', 'forma de pagamento', 'method']);
    match('party', ['fonte / pagador', 'fonte/pagador', 'pagador', 'fonte']);
    match('description', [
      'descricao / estabelecimento',
      'descricao/estabelecimento',
      'descricao',
      'estabelecimento',
      'description',
    ]);
    if (text == 'status') result.putIfAbsent('status', () => entry.key);
    match('amount', ['valor total', 'valor']);
    match('recurring', ['mensalmente', 'recorrente', 'repetir mensalmente']);
    match('category', ['categoria', 'category']);
    match('card', ['cartao utilizado', 'cartao', 'card']);
    match('count', ['numero de parcelas', 'n parcelas', 'quantidade']);
    if (text == 'parcela' || text == 'numero da parcela') {
      result.putIfAbsent('part', () => entry.key);
    }
    match('partAmount', [
      'valor parcela mes',
      'valor da parcela',
      'valor parcela',
    ]);
    match('firstMonth', ['mes fatura', 'primeira fatura', 'fatura inicial']);
    match('limit', ['limite total', 'limite do cartao', 'limite']);
    match('closingDay', ['dia de fechamento', 'fechamento']);
    match('dueDay', ['dia de vencimento', 'vencimento']);
  }
  return result;
}

Map<String, String> _extract(Map<int, String> row, Map<String, int> columns) =>
    {
      for (final entry in columns.entries)
        if (row.containsKey(entry.value)) entry.key: row[entry.value]!,
    };

bool _isHeader(Map<int, String> cells) {
  final columns = _columns(cells);
  return columns.containsKey('date') &&
      columns.containsKey('description') &&
      (columns.containsKey('amount') || columns.containsKey('card'));
}

String _date(String source) {
  final value = source.trim();
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(value);
  if (iso != null) {
    return '${iso.group(1)!}-${iso.group(2)!.padLeft(2, '0')}-${iso.group(3)!.padLeft(2, '0')}';
  }
  final brazil = RegExp(
    r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})',
  ).firstMatch(value);
  if (brazil != null) {
    return '${brazil.group(3)!}-${brazil.group(2)!.padLeft(2, '0')}-${brazil.group(1)!.padLeft(2, '0')}';
  }
  final serial = double.tryParse(value);
  if (serial != null && serial > 0 && serial < 2958466) {
    final date = DateTime.utc(1899, 12, 30).add(Duration(days: serial.floor()));
    return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }
  return '';
}

String? _month(String source) {
  final value = source.trim();
  final iso = RegExp(r'^(\d{4})-(\d{1,2})').firstMatch(value);
  if (iso != null) return '${iso.group(1)!}-${iso.group(2)!.padLeft(2, '0')}';
  final brazil = RegExp(r'^(\d{1,2})/(\d{4})').firstMatch(value);
  if (brazil != null) {
    return '${brazil.group(2)!}-${brazil.group(1)!.padLeft(2, '0')}';
  }
  final serial = double.tryParse(value);
  if (serial != null && serial > 0 && serial < 2958466) {
    final date = DateTime.utc(1899, 12, 30).add(Duration(days: serial.floor()));
    return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';
  }
  return _monthFromName(value);
}

String? _monthFromName(String source) {
  final value = _normal(source);
  final match =
      RegExp(r'([a-z]+)[^0-9]{0,8}(20\d{2})').firstMatch(value) ??
      RegExp(r'(20\d{2})[^a-z]{0,8}([a-z]+)').firstMatch(value);
  if (match == null) return null;
  final first = match.group(1)!;
  final year = first.startsWith('20') ? first : match.group(2)!;
  final name = first.startsWith('20') ? match.group(2)! : first;
  final month =
      _months[name] ??
      _months.entries
          .where((item) => item.key.length > 3 && name.startsWith(item.key))
          .map((item) => item.value)
          .firstOrNull;
  return month == null ? null : '$year-$month';
}

String _amount(String source) {
  var value = source.trim().replaceAll(RegExp(r'[^\d,\.\-+]'), '');
  if (value.isEmpty) return '';
  final comma = value.lastIndexOf(',');
  final dot = value.lastIndexOf('.');
  if (comma >= 0 && dot >= 0) {
    value = comma > dot
        ? value.replaceAll('.', '').replaceFirst(',', '.')
        : value.replaceAll(',', '');
  } else if (comma >= 0) {
    value = value.replaceAll('.', '').replaceFirst(',', '.');
  } else if ('.'.allMatches(value).length > 1) {
    final last = value.lastIndexOf('.');
    value =
        value.substring(0, last).replaceAll('.', '') + value.substring(last);
  }
  final amount = double.tryParse(value);
  return amount == null || !amount.isFinite ? '' : amount.toStringAsFixed(2);
}

String _status(String source) {
  final value = _normal(source);
  if (value.contains('pendente') ||
      value.contains('aberto') ||
      value.contains('nao pago')) {
    return 'pending';
  }
  if (value.contains('pago') ||
      value.contains('recebido') ||
      value.contains('concluido')) {
    return 'settled';
  }
  return 'pending';
}

String _recurring(String source) {
  final value = _normal(source);
  return value == 'sim' || value == 'yes' || value == 'true' ? 'true' : 'false';
}

String _normal(String source) => source
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('à', 'a')
    .replaceAll('ã', 'a')
    .replaceAll('â', 'a')
    .replaceAll('é', 'e')
    .replaceAll('ê', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ô', 'o')
    .replaceAll('õ', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
