import 'dart:convert';
import 'dart:typed_data';

// Keep the local account key opaque; never expose the source account number.
import 'package:crypto/crypto.dart';

/// One signed movement read from a bank or card statement.
///
/// [cents] preserves the source sign: positive is an inflow, negative is an
/// outflow for bank statements. Card formats may use the issuer's convention,
/// so callers can choose how to interpret those rows.
class StatementRow {
  const StatementRow({
    required this.date,
    required this.description,
    required this.cents,
    required this.externalId,
    required this.accountKey,
    required this.line,
    this.isCreditCard = false,
    this.ownTransfer = false,
    this.financedTransfer = false,
    this.transferPrincipal,
  });

  /// Date in YYYY-MM-DD form.
  final String date;
  final String description;
  final int cents;
  final String? externalId;

  /// A SHA-256 digest derived from the OFX account identifier, when present.
  final String? accountKey;

  /// One-based source line where the transaction starts.
  final int line;

  /// True when the document explicitly identifies credit-card movements.
  final bool isCreditCard;
  final bool ownTransfer;
  final bool financedTransfer;

  /// Principal in this row, excluding financing charges, in cents.
  final int? transferPrincipal;
}

/// Reads OFX 1 SGML, OFX 2 XML, or a delimited CSV bank/card statement.
/// Invalid or incomplete transaction rows throw [FormatException] with the
/// file name and source line instead of being silently skipped.
List<StatementRow> readStatement(Uint8List bytes, String fileName) {
  if (bytes.isEmpty) throw FormatException('$fileName: arquivo vazio');
  final text = _decode(bytes).replaceFirst('\uFEFF', '');
  if (RegExp(r'<\s*OFX\b', caseSensitive: false).hasMatch(text) ||
      RegExp(
        r'^OFXHEADER\s*:',
        multiLine: true,
        caseSensitive: false,
      ).hasMatch(text)) {
    return _readOfx(text, fileName);
  }
  return _readCsv(text, fileName);
}

List<StatementRow> _readOfx(String source, String fileName) {
  final statements = RegExp(
    r'<\s*(?:CC)?STMTRS\s*>',
    caseSensitive: false,
  ).allMatches(source);
  if (statements.length > 1) {
    throw FormatException(
      '$fileName: exporte um extrato por conta ou cartão e importe-os separadamente',
    );
  }
  final currency = _tag(source, 'CURDEF')?.trim().toUpperCase();
  if (currency == null || currency.isEmpty) {
    throw FormatException('$fileName: moeda CURDEF ausente no OFX');
  }
  if (currency != 'BRL') {
    throw FormatException(
      '$fileName: moeda OFX $currency não é suportada; esperado BRL',
    );
  }

  final accountId = _tag(source, 'ACCTID')?.trim();
  final bankId = _tag(source, 'BANKID')?.trim();
  final identity = [
    if (bankId != null && bankId.isNotEmpty) bankId,
    if (accountId != null && accountId.isNotEmpty) accountId,
  ].join('|');
  final accountKey = identity.isEmpty
      ? null
      : 'ofx-${sha256.convert(utf8.encode(identity)).toString()}';
  final isCreditCard = RegExp(
    r'<\s*(CCSTMTRS|CCACCTFROM)\b',
    caseSensitive: false,
  ).hasMatch(source);

  final rows = <StatementRow>[];
  final transactionPattern = RegExp(
    r'<\s*STMTTRN\s*>([\s\S]*?)<\s*/\s*STMTTRN\s*>',
    caseSensitive: false,
  );
  final transactions = transactionPattern.allMatches(source).toList();
  final openings = RegExp(
    r'<\s*STMTTRN\s*>',
    caseSensitive: false,
  ).allMatches(source);
  if (openings.length != transactions.length) {
    throw FormatException('$fileName: registro OFX de movimentação incompleto');
  }
  for (final match in transactions) {
    final block = match.group(1)!;
    final line = _lineAt(source, match.start);
    final type = _tag(block, 'TRNTYPE')?.trim().toUpperCase();
    final rawDate = _tag(block, 'DTPOSTED')?.trim();
    final rawAmount = _tag(block, 'TRNAMT')?.trim();
    final name = _tag(block, 'NAME')?.trim();
    final payee = _tag(block, 'PAYEE')?.trim();
    final memo = _tag(block, 'MEMO')?.trim();
    final description = [name, payee, memo]
        .where((value) => value != null && value.isNotEmpty)
        .cast<String>()
        .toSet()
        .join(' — ');

    // Some issuers include a balance record in the transaction list. It is
    // safe to ignore only when the record explicitly identifies itself.
    if (type == 'BALANCE' || _isBalanceDescription(description)) continue;
    if (rawDate == null || rawDate.isEmpty) {
      throw _rowError(fileName, line, 'DTPOSTED ausente no registro OFX');
    }
    if (rawAmount == null || rawAmount.isEmpty) {
      throw _rowError(fileName, line, 'TRNAMT ausente no registro OFX');
    }
    if (description.isEmpty) {
      throw _rowError(
        fileName,
        line,
        'descrição NAME, PAYEE ou MEMO ausente no registro OFX',
      );
    }
    rows.add(
      StatementRow(
        date: _parseOfxDate(rawDate, fileName, line),
        description: description,
        cents: _parseOfxAmount(rawAmount, fileName, line),
        externalId: _tag(block, 'FITID')?.trim().nonEmpty,
        accountKey: accountKey,
        line: line,
        isCreditCard: isCreditCard,
      ),
    );
  }
  if (rows.isEmpty) {
    throw FormatException(
      '$fileName: nenhum registro STMTTRN válido foi encontrado no OFX',
    );
  }
  return List.unmodifiable(rows);
}

List<StatementRow> _readCsv(String source, String fileName) {
  final records = _csvRecords(source, fileName);
  final headerIndex = records.indexWhere(
    (record) => record.fields.any((field) => field.trim().isNotEmpty),
  );
  if (headerIndex < 0) {
    throw FormatException('$fileName: cabeçalho CSV não encontrado');
  }
  final headerRecord = records[headerIndex];
  final headers = headerRecord.fields.map(_normalizeHeader).toList();
  final dateIndex = _findHeader(headers, const [
    'data',
    'date',
    'transactiondate',
    'datadelancamento',
    'posteddate',
  ]);
  final descriptionIndex = _findHeader(headers, const [
    'descricao',
    'description',
    'title',
    'titulo',
    'historico',
    'memo',
    'name',
  ]);
  final amountIndex = _findHeader(headers, const [
    'valor',
    'amount',
    'value',
    'quantia',
  ]);
  if (dateIndex == null || descriptionIndex == null || amountIndex == null) {
    throw FormatException(
      '$fileName: cabeçalho CSV precisa ter data/date, descrição/title e valor/amount',
    );
  }
  final idIndex = _findHeader(headers, const [
    'identificador',
    'id',
    'fitid',
    'externalid',
    'transactionid',
  ]);
  final signIndex = _findHeader(headers, const ['sinal', 'sign']);
  final typeIndex = _findHeader(headers, const [
    'tipo',
    'type',
    'debito credito',
    'debitcredit',
  ]);
  final rows = <StatementRow>[];
  final expectedColumnCount = headers.length;

  for (final record in records.skip(headerIndex + 1)) {
    if (record.fields.every((field) => field.trim().isEmpty)) continue;
    var fields = record.fields;
    // Some Brazilian CSV files use commas both as the column delimiter and
    // as an unquoted decimal separator. Recover only the unambiguous case:
    // exactly one surplus column and two adjacent numeric amount fragments.
    if (fields.length == expectedColumnCount + 1 &&
        amountIndex + 1 < fields.length &&
        RegExp(r'^\d+$').hasMatch(fields[amountIndex].trim()) &&
        RegExp(r'^\d{1,2}$').hasMatch(fields[amountIndex + 1].trim())) {
      fields = List<String>.of(fields)
        ..[amountIndex] = '${fields[amountIndex]},${fields[amountIndex + 1]}'
        ..removeAt(amountIndex + 1);
    }
    final maxIndex = [
      dateIndex,
      descriptionIndex,
      amountIndex,
      ?idIndex,
      ?signIndex,
      ?typeIndex,
    ].reduce((a, b) => a > b ? a : b);
    if (fields.length <= maxIndex) {
      throw _rowError(
        fileName,
        record.line,
        'linha incompleta: faltam colunas obrigatórias',
      );
    }
    final rawDate = fields[dateIndex].trim();
    final description = fields[descriptionIndex].trim();
    final rawAmount = fields[amountIndex].trim();
    if (rawDate.isEmpty || description.isEmpty || rawAmount.isEmpty) {
      if (_isBalanceDescription(description)) continue;
      throw _rowError(
        fileName,
        record.line,
        'linha incompleta: data, descrição e valor são obrigatórios',
      );
    }
    if (_isBalanceDescription(description)) continue;
    var cents = _parseAmount(rawAmount, fileName, record.line);
    final sign = signIndex == null
        ? ''
        : fields[signIndex].trim().toLowerCase();
    final type = typeIndex == null
        ? ''
        : fields[typeIndex].trim().toLowerCase();
    final direction = _direction('$sign $type');
    // If the file already has an explicit signed number, preserve it. When
    // the number is unsigned, an explicit debit/credit column supplies sign.
    if (!_hasExplicitSign(rawAmount) && direction != null) {
      cents = direction < 0 ? -cents.abs() : cents.abs();
    }
    rows.add(
      StatementRow(
        date: _parseCsvDate(
          rawDate,
          fileName,
          record.line,
          monthFirst: headers[dateIndex] == 'date',
        ),
        description: description,
        cents: cents,
        externalId: idIndex == null ? null : fields[idIndex].trim().nonEmpty,
        accountKey: null,
        line: record.line,
        isCreditCard: false,
      ),
    );
  }
  if (rows.isEmpty) {
    throw FormatException(
      '$fileName: CSV não contém linhas de movimentação válidas',
    );
  }
  return List.unmodifiable(rows);
}

String _decode(Uint8List bytes) {
  try {
    return utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

String? _tag(String source, String name) {
  final pattern = RegExp(
    '<\\s*${RegExp.escape(name)}\\s*>([^<]*)',
    caseSensitive: false,
  );
  final match = pattern.firstMatch(source);
  if (match == null) return null;
  return _decodeEntities(match.group(1)!.trim());
}

String _decodeEntities(String value) => value
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'");

String _parseOfxDate(String value, String fileName, int line) {
  final match = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(value);
  if (match == null) {
    throw _rowError(fileName, line, 'DTPOSTED inválido: $value');
  }
  return _validatedDate(
    match.group(1)!,
    match.group(2)!,
    match.group(3)!,
    fileName,
    line,
  );
}

String _parseCsvDate(
  String value,
  String fileName,
  int line, {
  bool monthFirst = false,
}) {
  final input = value.trim();
  final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(input);
  if (iso != null) {
    return _validatedDate(
      iso.group(1)!,
      iso.group(2)!,
      iso.group(3)!,
      fileName,
      line,
    );
  }
  final compact = RegExp(r'^(\d{4})(\d{2})(\d{2})$').firstMatch(input);
  if (compact != null) {
    return _validatedDate(
      compact.group(1)!,
      compact.group(2)!,
      compact.group(3)!,
      fileName,
      line,
    );
  }
  final parts = RegExp(
    r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})$',
  ).firstMatch(input);
  if (parts != null) {
    var first = int.parse(parts.group(1)!);
    var second = int.parse(parts.group(2)!);
    var year = int.parse(parts.group(3)!);
    if (year < 100) year += year < 70 ? 2000 : 1900;
    // Prefer Brazilian day/month order unless only the second value can be
    // the month, which unambiguously signals US month/day order.
    if ((first <= 12 && second > 12) ||
        (monthFirst && first <= 12 && second <= 12)) {
      final swap = first;
      first = second;
      second = swap;
    }
    return _validatedDate('$year', '$second', '$first', fileName, line);
  }
  final timestamp = DateTime.tryParse(input);
  if (timestamp != null) {
    return '${timestamp.year.toString().padLeft(4, '0')}-${timestamp.month.toString().padLeft(2, '0')}-${timestamp.day.toString().padLeft(2, '0')}';
  }
  throw _rowError(fileName, line, 'data inválida: $value');
}

String _validatedDate(
  String yearText,
  String monthText,
  String dayText,
  String fileName,
  int line,
) {
  final year = int.parse(yearText);
  final month = int.parse(monthText);
  final day = int.parse(dayText);
  final parsed = DateTime.utc(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    throw _rowError(
      fileName,
      line,
      'data inválida: $yearText-$monthText-$dayText',
    );
  }
  return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

int _parseAmount(String value, String fileName, int line) {
  if (RegExp(r'US\$|€|£', caseSensitive: false).hasMatch(value)) {
    throw _rowError(fileName, line, 'moeda diferente de BRL');
  }
  var input = value
      .trim()
      .replaceAll(RegExp(r'R\$|\$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s'), '');
  if (input.isEmpty) throw _rowError(fileName, line, 'valor vazio');
  var negative = false;
  if (input.startsWith('(') && input.endsWith(')')) {
    negative = true;
    input = input.substring(1, input.length - 1);
  }
  if (input.startsWith('-') || input.endsWith('-')) {
    negative = !negative;
    input = input.replaceAll('-', '');
  } else {
    input = input.replaceAll('+', '');
  }
  if (!RegExp(r'^\d[\d.,]*$').hasMatch(input)) {
    throw _rowError(fileName, line, 'valor inválido: $value');
  }
  final comma = input.lastIndexOf(',');
  final dot = input.lastIndexOf('.');
  String normalized;
  if (comma >= 0 && dot >= 0) {
    final decimalAt = comma > dot ? comma : dot;
    final whole = input.substring(0, decimalAt).replaceAll(RegExp(r'[,.]'), '');
    final decimals = input
        .substring(decimalAt + 1)
        .replaceAll(RegExp(r'[,.]'), '');
    normalized = '$whole.${decimals.isEmpty ? '0' : decimals}';
  } else if (comma >= 0 || dot >= 0) {
    final separator = comma >= 0 ? ',' : '.';
    final pieces = input.split(separator);
    if (pieces.length > 2) {
      final last = pieces.last;
      if (pieces.skip(1).every((piece) => piece.length == 3)) {
        normalized = pieces.join();
      } else {
        pieces.removeLast();
        normalized = '${pieces.join()}.$last';
      }
    } else if (pieces.last.length == 3 && pieces.first.isNotEmpty) {
      normalized = pieces.join(); // 1,234 / 1.234 is a grouped integer.
    } else {
      normalized = '${pieces.first}.${pieces.last}';
    }
  } else {
    normalized = input;
  }
  final amount = num.tryParse(normalized);
  if (amount == null || !amount.isFinite) {
    throw _rowError(fileName, line, 'valor inválido: $value');
  }
  final cents = (amount * 100).round();
  return negative ? -cents : cents;
}

int _parseOfxAmount(String value, String fileName, int line) {
  final match = RegExp(r'^([+-]?)(\d+)(?:[.,](\d{1,2}))?$').firstMatch(value);
  if (match == null) {
    throw _rowError(
      fileName,
      line,
      'TRNAMT inválido: use um valor em centavos',
    );
  }
  final digits = match.group(2)! + (match.group(3) ?? '').padRight(2, '0');
  final cents = int.tryParse(digits);
  if (cents == null) {
    throw _rowError(fileName, line, 'TRNAMT fora do intervalo suportado');
  }
  return match.group(1) == '-' ? -cents : cents;
}

bool _hasExplicitSign(String value) =>
    value.trim().startsWith('-') ||
    value.trim().startsWith('+') ||
    (value.trim().startsWith('(') && value.trim().endsWith(')'));

int? _direction(String value) {
  final trimmed = value.trim();
  if (trimmed == '-') return -1;
  if (trimmed == '+') return 1;
  final normalized = _normalizeHeader(value);
  if (normalized.contains('saida') ||
      normalized.contains('debito') ||
      normalized.contains('debit') ||
      normalized.contains('outflow') ||
      normalized.contains('expense')) {
    return -1;
  }
  if (normalized.contains('entrada') ||
      normalized.contains('credito') ||
      normalized.contains('credit') ||
      normalized.contains('inflow') ||
      normalized.contains('income')) {
    return 1;
  }
  return null;
}

bool _isBalanceDescription(String description) {
  final normalized = _normalizeHeader(description).trim();
  return const {
    'saldo anterior',
    'saldo inicial',
    'saldo final',
    'saldo do dia',
    'saldo em conta',
    'opening balance',
    'closing balance',
    'balance brought forward',
  }.contains(normalized);
}

String _normalizeHeader(String value) => value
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
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();

int? _findHeader(List<String> headers, List<String> candidates) {
  for (var i = 0; i < headers.length; i++) {
    final compact = headers[i].replaceAll(' ', '');
    if (candidates.contains(headers[i]) || candidates.contains(compact)) {
      return i;
    }
  }
  return null;
}

List<_CsvRecord> _csvRecords(String source, String fileName) {
  final first = source.indexOf(RegExp(r'\S'));
  if (first < 0) {
    return const [];
  }
  final delimiter = _detectDelimiter(
    source.substring(
      first,
      source.indexOf('\n', first) < 0
          ? source.length
          : source.indexOf('\n', first),
    ),
  );
  final records = <_CsvRecord>[];
  var fields = <String>[];
  final field = StringBuffer();
  var quoted = false;
  var line = 1;
  var recordLine = 1;
  for (var i = 0; i < source.length; i++) {
    final char = source[i];
    if (quoted) {
      if (char == '"') {
        if (i + 1 < source.length && source[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(char);
        if (char == '\n') line++;
      }
    } else if (char == '"' && field.isEmpty) {
      quoted = true;
    } else if (char == delimiter) {
      fields.add(field.toString());
      field.clear();
    } else if (char == '\n' || char == '\r') {
      if (char == '\r' && i + 1 < source.length && source[i + 1] == '\n') i++;
      fields.add(field.toString());
      field.clear();
      records.add(_CsvRecord(List.unmodifiable(fields), recordLine));
      fields = <String>[];
      line++;
      recordLine = line;
    } else {
      field.write(char);
    }
  }
  if (quoted) {
    throw FormatException(
      '$fileName: linha $recordLine: campo CSV com aspas não fechado',
    );
  }
  if (field.isNotEmpty || fields.isNotEmpty) {
    fields.add(field.toString());
    records.add(_CsvRecord(List.unmodifiable(fields), recordLine));
  }
  return records;
}

String _detectDelimiter(String header) {
  final counts = <String, int>{',': 0, ';': 0, '\t': 0};
  var quoted = false;
  for (var i = 0; i < header.length; i++) {
    final char = header[i];
    if (char == '"') {
      if (quoted && i + 1 < header.length && header[i + 1] == '"') {
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && counts.containsKey(char)) {
      counts[char] = counts[char]! + 1;
    }
  }
  final selected = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
  if (selected.value == 0) {
    throw const FormatException('Cabeçalho CSV sem delimitador reconhecido');
  }
  return selected.key;
}

FormatException _rowError(String fileName, int line, String message) =>
    FormatException('$fileName: linha $line: $message');
int _lineAt(String source, int offset) =>
    '\n'.allMatches(source.substring(0, offset)).length + 1;

class _CsvRecord {
  const _CsvRecord(this.fields, this.line);
  final List<String> fields;
  final int line;
}

extension on String? {
  String? get nonEmpty =>
      this == null || this!.trim().isEmpty ? null : this!.trim();
}
