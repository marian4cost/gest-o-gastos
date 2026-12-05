import 'package:gestao_gastos/statement_reader.dart';

/// Reads a conservative, line-oriented subset of text extracted from a PDF
/// bank or card statement. It does not extract PDF bytes itself.
///
/// Each transaction must fit on one line and contain a complete date,
/// description, and BRL amount. Ambiguous rows fail with a line-numbered
/// [FormatException]. The amount keeps its printed sign; D/C suffixes are
/// applied only when they explicitly communicate debit/credit direction.
List<StatementRow> readPdfStatement(String text, String fileName) {
  if (text.trim().isEmpty) {
    throw FormatException('$fileName: texto do PDF vazio');
  }
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  final normalized = lines.map(_normalize).toList();
  final balanceHeaderIndex = normalized.indexWhere((line) {
    final hasDate = line.contains('data') || line.contains('date');
    final hasDescription =
        line.contains('descricao') ||
        line.contains('historico') ||
        line.contains('lancamento') ||
        line.contains('description');
    final hasAmount =
        line.contains('valor') ||
        line.contains('amount') ||
        line.contains('movimento');
    return hasDate && hasDescription && hasAmount && line.contains('saldo');
  });
  if (balanceHeaderIndex >= 0) {
    final header = normalized[balanceHeaderIndex];
    final amountIndex = _firstColumnIndex(header, const [
      'valor',
      'amount',
      'movimento',
    ]);
    final balanceIndex = header.indexOf('saldo');
    if (amountIndex < 0 || balanceIndex < 0 || amountIndex > balanceIndex) {
      throw FormatException(
        '$fileName: linha ${balanceHeaderIndex + 1}: cabeçalho ambíguo; a coluna Valor precisa vir antes de Saldo',
      );
    }
  }
  final balanceColumn = balanceHeaderIndex >= 0;
  final rows = <StatementRow>[];

  for (var index = 0; index < lines.length; index++) {
    final sourceLine = index + 1;
    final raw = lines[index].trim();
    if (raw.isEmpty) continue;
    final dateMatch = _dateAtStart.firstMatch(raw);
    if (dateMatch == null) {
      if (_isFooterOrHeading(normalized[index])) continue;
      // Text extraction frequently wraps a transaction across PDF lines.
      // Such data cannot be reliably associated with its amount, so surface
      // a clear error when a non-header line resembles a movement row.
      if (_looksLikeMoney(raw) && !_isFooterOrHeading(normalized[index])) {
        throw _error(
          fileName,
          sourceLine,
          'linha com valor sem data; cada movimentação deve estar em uma linha',
        );
      }
      continue;
    }

    final date = _parseDate(dateMatch.group(1)!, fileName, sourceLine);
    final rest = raw.substring(dateMatch.end).trim();
    if (_isFooterOrHeading(_normalize(rest))) continue;

    if (RegExp(
      r'US\$|\bUSD\b|\bEUR\b|€|\bGBP\b|£',
      caseSensitive: false,
    ).hasMatch(rest)) {
      throw _error(
        fileName,
        sourceLine,
        'moeda diferente de BRL não é suportada',
      );
    }

    final candidates = _moneyTokens(rest);
    if (candidates.isEmpty) {
      throw _error(fileName, sourceLine, 'valor em BRL não encontrado');
    }
    final expected = balanceColumn ? 2 : 1;
    if (candidates.length != expected) {
      final explanation = balanceColumn
          ? 'esperava valor e saldo conforme o cabeçalho, encontrei ${candidates.length} valores'
          : 'linha ambígua: encontrei ${candidates.length} valores e o cabeçalho não identifica coluna de saldo';
      throw _error(fileName, sourceLine, explanation);
    }
    final movement = candidates.first;
    final amount = _parsePrintedAmount(
      movement.value,
      movement.direction,
      fileName,
      sourceLine,
    );
    var description = rest;
    // Remove numbers from right to left so the original offsets remain valid.
    for (final token in candidates.reversed) {
      description = description.replaceRange(token.start, token.end, ' ');
    }
    description = description
        .replaceAll(RegExp(r'R\$', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (description.isEmpty) {
      throw _error(fileName, sourceLine, 'descrição ausente');
    }
    rows.add(
      StatementRow(
        date: date,
        description: description,
        cents: amount,
        externalId: null,
        accountKey: null,
        line: sourceLine,
        // The surrounding statement header is not a reliable account selector:
        // a bank statement can mention a card payment. The UI owns this choice.
        isCreditCard: false,
      ),
    );
  }

  if (rows.isEmpty) {
    throw FormatException(
      '$fileName: nenhuma movimentação válida encontrada no texto do PDF',
    );
  }
  return List.unmodifiable(rows);
}

final RegExp _dateAtStart = RegExp(
  r'^\s*(\d{1,2}[/.\-]\d{1,2}[/.\-]\d{4}|\d{4}-\d{2}-\d{2})\b',
);

String _parseDate(String value, String fileName, int line) {
  int year;
  int month;
  int day;
  final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (iso != null) {
    year = int.parse(iso.group(1)!);
    month = int.parse(iso.group(2)!);
    day = int.parse(iso.group(3)!);
  } else {
    final parts = RegExp(
      r'^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})$',
    ).firstMatch(value);
    if (parts == null) throw _error(fileName, line, 'data inválida: $value');
    day = int.parse(parts.group(1)!);
    month = int.parse(parts.group(2)!);
    year = int.parse(parts.group(3)!);
  }
  final date = DateTime.utc(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    throw _error(fileName, line, 'data inválida: $value');
  }
  return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

List<_MoneyToken> _moneyTokens(String text) {
  final tokens = <_MoneyToken>[];
  final pattern = RegExp(
    r'(?<![\d/])([+-]\s*)?(R\$\s*)?([+-]?\s*\(?\d[\d. ]*(?:,\d{2}|\.\d{2})?\)?)(?:\s*(DB|CR|D|C)\b)?',
    caseSensitive: false,
  );
  for (final match in pattern.allMatches(text)) {
    final printed = '${match.group(1) ?? ''}${match.group(3) ?? ''}'.trim();
    if (printed.isEmpty) continue;
    final currency = match.group(2) != null;
    final direction = match.group(4)?.toUpperCase();
    // An amount in a description (e.g. installment 3) is not considered a
    // value unless it has cents, a currency marker, a D/C marker, or is the
    // final token on the row.
    final isAtEnd = text.substring(match.end).trim().isEmpty;
    final hasCents = RegExp(r'[,.]\d{2}\)?$').hasMatch(printed);
    if (!(currency || direction != null || hasCents || isAtEnd)) continue;
    tokens.add(
      _MoneyToken(
        start: match.start,
        end: match.end,
        value: printed,
        direction: direction,
      ),
    );
  }
  return tokens;
}

int _parsePrintedAmount(
  String value,
  String? direction,
  String fileName,
  int line,
) {
  var input = value.replaceAll(RegExp(r'\s'), '');
  final explicitNegative =
      input.startsWith('-') || (input.startsWith('(') && input.endsWith(')'));
  final explicitPositive = input.startsWith('+');
  if ((direction == 'D' || direction == 'DB') && explicitPositive) {
    throw _error(
      fileName,
      line,
      'sinal positivo conflita com marcador de débito',
    );
  }
  if ((direction == 'C' || direction == 'CR') && explicitNegative) {
    throw _error(
      fileName,
      line,
      'sinal negativo conflita com marcador de crédito',
    );
  }
  var negative = explicitNegative;
  input = input
      .replaceAll(RegExp(r'^[+-]'), '')
      .replaceAll('(', '')
      .replaceAll(')', '');
  final comma = input.lastIndexOf(',');
  final dot = input.lastIndexOf('.');
  String normalized;
  if (comma >= 0 && dot >= 0) {
    final decimalAt = comma > dot ? comma : dot;
    normalized =
        '${input.substring(0, decimalAt).replaceAll(RegExp(r'[,.]'), '')}.${input.substring(decimalAt + 1).replaceAll(RegExp(r'[,.]'), '')}';
  } else if (comma >= 0 || dot >= 0) {
    final separator = comma >= 0 ? ',' : '.';
    final parts = input.split(separator);
    if (parts.length == 2 && parts.last.length == 2) {
      normalized = '${parts.first}.${parts.last}';
    } else if (parts.length > 1 &&
        parts.skip(1).every((part) => part.length == 3)) {
      normalized = parts.join();
    } else {
      throw _error(fileName, line, 'valor ambíguo: $value');
    }
  } else {
    normalized = input;
  }
  final amount = num.tryParse(normalized);
  if (amount == null || !amount.isFinite) {
    throw _error(fileName, line, 'valor inválido: $value');
  }
  if (!explicitNegative &&
      !explicitPositive &&
      (direction == 'D' || direction == 'DB')) {
    negative = true;
  }
  if (!explicitNegative &&
      !explicitPositive &&
      (direction == 'C' || direction == 'CR')) {
    negative = false;
  }
  final cents = (amount * 100).round();
  return negative ? -cents.abs() : cents.abs();
}

bool _looksLikeMoney(String line) => RegExp(
  r'(?:R\$\s*)?[+-]?\d[\d., ]*\d(?:\s*[DC])?\s*$',
  caseSensitive: false,
).hasMatch(line);

bool _isFooterOrHeading(String value) {
  final normalized = _normalize(value);
  return normalized.isEmpty ||
      normalized.startsWith('saldo anterior') ||
      normalized.startsWith('saldo inicial') ||
      normalized.startsWith('saldo final') ||
      normalized.startsWith('saldo do dia') ||
      normalized.startsWith('saldo em') ||
      normalized.startsWith('total da fatura') ||
      normalized.startsWith('total de compras') ||
      normalized.startsWith('total geral') ||
      normalized.startsWith('total a pagar') ||
      normalized.startsWith('pagamento minimo') ||
      normalized.startsWith('saldo total') ||
      normalized.startsWith('subtotal') ||
      normalized.startsWith('data descricao valor') ||
      normalized.startsWith('data historico valor');
}

String _normalize(String value) => value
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

int _firstColumnIndex(String header, List<String> names) {
  final positions = names
      .map(header.indexOf)
      .where((index) => index >= 0)
      .toList();
  if (positions.isEmpty) return -1;
  return positions.reduce((a, b) => a < b ? a : b);
}

FormatException _error(String fileName, int line, String message) =>
    FormatException('$fileName: linha $line: $message');

class _MoneyToken {
  const _MoneyToken({
    required this.start,
    required this.end,
    required this.value,
    required this.direction,
  });
  final int start;
  final int end;
  final String value;
  final String? direction;
}
