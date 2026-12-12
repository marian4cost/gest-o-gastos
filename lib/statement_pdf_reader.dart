import 'package:gestao_gastos/statement_reader.dart';
import 'package:gestao_gastos/nubank_pdf_parser.dart';
import 'mercado_pago_invoice.dart';
import 'nubank_invoice.dart';

/// Reads supported bank-statement layouts from text extracted from a PDF.
/// Text extraction itself is performed by the caller. Date groups and wrapped
/// descriptions are retained across lines; ambiguous or incomplete movements
/// fail with a line-numbered [FormatException]. Amounts keep their printed
/// signs; D/C suffixes are applied only when they explicitly set direction.
List<StatementRow> readPdfStatement(String text, String fileName) {
  if (text.trim().isEmpty) {
    throw FormatException('$fileName: texto do PDF vazio');
  }
  final mercadoPagoRows = tryReadMercadoPagoInvoice(text, fileName);
  if (mercadoPagoRows != null) return mercadoPagoRows;
  final nubankInvoiceRows = tryReadNubankInvoice(text, fileName);
  if (nubankInvoiceRows != null) return nubankInvoiceRows;
  final nubankRows = tryReadNubankPdfStatement(text, fileName);
  if (nubankRows != null) return nubankRows;
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  final normalized = lines.map(_normalize).toList();
  final statementYear = _statementYear(normalized, fileName);
  final balanceHeaderIndex = normalized.indexWhere(_isBalanceHeaderLine);
  final hasBalanceHeader =
      balanceHeaderIndex >= 0 || _hasSplitBalanceHeader(normalized);
  if (balanceHeaderIndex >= 0) {
    final header = normalized[balanceHeaderIndex];
    final amountIndex = _firstColumnIndex(header, const [
      'valor',
      'amount',
      'movimento',
    ]);
    // A dated daily-balance title may share the line with the table headings.
    final balanceIndex = header.lastIndexOf('saldo');
    if (amountIndex < 0 || balanceIndex < 0 || amountIndex > balanceIndex) {
      throw FormatException(
        '$fileName: linha ${balanceHeaderIndex + 1}: cabeçalho ambíguo; a coluna Valor precisa vir antes de Saldo',
      );
    }
  }
  final balanceColumn = hasBalanceHeader;
  final dailyBalanceColumns = normalized.any(
    (line) =>
        line.contains('saldo do dia') &&
        line.contains('valor') &&
        line.contains('saldo'),
  );
  final hasOperationIdColumn = normalized.join(' ').contains('id da operacao');
  final rows = <StatementRow>[];
  DateTime? currentDate;
  var pendingDescription = '';
  int? pendingDescriptionLine;
  var skipSplitBalance = false;
  var inPageFooter = false;
  var reachedMovements = false;

  for (var index = 0; index < lines.length; index++) {
    final sourceLine = index + 1;
    final raw = lines[index].trim();
    if (raw.isEmpty) continue;
    final normalizedLine = normalized[index];
    final dateMatch = _dateOnLine(raw);
    if (inPageFooter) {
      if (dateMatch != null || _looksLikeTransactionLabel(normalizedLine)) {
        inPageFooter = false;
      } else {
        continue;
      }
    }
    final header = _isTableHeader(normalizedLine);
    if (header) reachedMovements = true;
    if (dateMatch != null) {
      currentDate = _parseFlexibleDate(
        dateMatch,
        statementYear,
        fileName,
        sourceLine,
      );
      reachedMovements = true;
    }

    if (_isFooterOrHeading(normalizedLine) || header) {
      // A dated daily-balance heading is useful context for the rows below it.
      // Repeated column headings on later pages do not start a new date group.
      if (!header &&
          !normalizedLine.contains('saldo do dia') &&
          !_isPageFooter(normalizedLine)) {
        currentDate = null;
      }
      pendingDescription = '';
      pendingDescriptionLine = null;
      if (_isPageFooter(normalizedLine)) inPageFooter = true;
      continue;
    }

    if (_isStatementSummary(normalizedLine)) {
      pendingDescription = '';
      pendingDescriptionLine = null;
      continue;
    }

    if (dateMatch == null && currentDate == null) {
      // Issuer PDFs put account identifiers and opening/closing summaries
      // before the transaction table. They are not movements.
      if (!reachedMovements) continue;
      if (!_looksLikeMoney(raw)) {
        if (raw.length < 180 && RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(raw)) {
          pendingDescription = [
            pendingDescription,
            raw,
          ].where((part) => part.isNotEmpty).join(' ');
          pendingDescriptionLine ??= sourceLine;
        }
        continue;
      }
      throw _error(fileName, sourceLine, 'movimentação sem data associável');
    }

    if (RegExp(
      r'US\$|\bUSD\b|\bEUR\b|€|\bGBP\b|£',
      caseSensitive: false,
    ).hasMatch(raw)) {
      throw _error(
        fileName,
        sourceLine,
        'moeda diferente de BRL não é suportada',
      );
    }

    final movementText = dateMatch == null
        ? raw
        : raw.substring(dateMatch.end).trim();
    final candidates = _moneyTokens(movementText);
    if (candidates.isEmpty) {
      // Many statement PDFs separate the description from the date/value
      // row. Keep only the nearest line as a candidate description.
      final descriptionPart = dateMatch == null ? raw : movementText;
      final nextNonEmptyLine = index + 1 < normalized.length
          ? normalized
                .skip(index + 1)
                .firstWhere((line) => line.isNotEmpty, orElse: () => '')
          : '';
      if (dateMatch == null &&
          currentDate != null &&
          rows.isNotEmpty &&
          !_looksLikeTransactionLabel(normalizedLine) &&
          _looksLikeTransactionLabel(nextNonEmptyLine) &&
          descriptionPart.length < 180 &&
          RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(descriptionPart)) {
        final previous = rows.removeLast();
        rows.add(
          StatementRow(
            date: previous.date,
            description: '${previous.description} $descriptionPart',
            cents: previous.cents,
            externalId: previous.externalId,
            accountKey: previous.accountKey,
            line: previous.line,
            isCreditCard: previous.isCreditCard,
          ),
        );
        continue;
      }
      if (descriptionPart.length < 180 &&
          RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(descriptionPart)) {
        pendingDescription = [
          pendingDescription,
          descriptionPart,
        ].where((part) => part.isNotEmpty).join(' ');
        pendingDescriptionLine ??= sourceLine;
      }
      continue;
    }

    // Plain text extraction can put a running-balance value on its own line
    // immediately after the corresponding movement value.
    if (skipSplitBalance &&
        balanceColumn &&
        candidates.length == 1 &&
        pendingDescription.isEmpty &&
        !RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(movementText)) {
      skipSplitBalance = false;
      continue;
    }
    skipSplitBalance = false;

    // A daily summary can contain a date and amount but is not an individual
    // transaction. Summary detection is intentionally label-based.
    if (_isStatementSummary(normalizedLine)) {
      pendingDescription = '';
      continue;
    }

    final hasBalanceColumns = balanceColumn || dailyBalanceColumns;
    final expected = hasBalanceColumns ? 2 : 1;
    final invalidCount = hasBalanceColumns
        ? candidates.isEmpty || candidates.length > 2
        : candidates.length != expected;
    if (invalidCount) {
      final explanation = hasBalanceColumns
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
    var description = movementText;
    // Remove numbers from right to left so the original offsets remain valid.
    for (final token in candidates.reversed) {
      description = description.replaceRange(token.start, token.end, ' ');
    }
    description = description.replaceAll(
      RegExp(r'R\$', caseSensitive: false),
      ' ',
    );
    if (hasOperationIdColumn) {
      description = description.replaceAll(RegExp(r'\b\d{6,}\b'), ' ');
    }
    description = description.replaceAll(RegExp(r'\s+'), ' ').trim();
    description = [
      pendingDescription,
      description,
    ].where((part) => part.isNotEmpty).join(' ');
    final transactionLine = pendingDescriptionLine ?? sourceLine;
    pendingDescription = '';
    pendingDescriptionLine = null;
    if (description.isEmpty) {
      // Don't turn balance values from a PDF cover/header into transactions.
      if (!reachedMovements) continue;
      throw _error(fileName, sourceLine, 'descrição ausente');
    }
    rows.add(
      StatementRow(
        date: _formatDate(currentDate!, fileName, sourceLine),
        description: description,
        cents: amount,
        externalId: null,
        accountKey: null,
        line: transactionLine,
        // The surrounding statement header is not a reliable account selector:
        // a bank statement can mention a card payment. The UI owns this choice.
        isCreditCard: false,
      ),
    );
    if (balanceColumn) {
      skipSplitBalance = true;
    }
  }

  if (pendingDescription.isNotEmpty) {
    throw _error(
      fileName,
      pendingDescriptionLine ?? lines.length,
      'movimentação sem valor',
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
  r'^\s*(?:(?:segunda|ter[cç]a|quarta|quinta|sexta|sab[aá]do|domingo)(?:-feira)?[,]?\s+)?(\d{1,2}[/.-]\d{1,2}(?:[/.-]\d{2,4})?|\d{4}-\d{2}-\d{2})\b',
);

final RegExp _textDateAtStart = RegExp(
  r'^\s*(?:(?:segunda|ter[cç]a|quarta|quinta|sexta|sab[aá]do|domingo)(?:-feira)?[,]?\s+)?(\d{1,2})\s+(?:de\s+)?(janeiro|jan|fevereiro|fev|mar[cç]o|mar|abril|abr|maio|mai|junho|jun|julho|jul|agosto|ago|setembro|set|outubro|out|novembro|nov|dezembro|dez)(?:\.?)(?:\s+de)?(?:\s+(\d{4}))?\b',
  caseSensitive: false,
);

_StatementDateMatch? _dateOnLine(String line) {
  final numeric = _dateAtStart.firstMatch(line);
  if (numeric != null) {
    return _StatementDateMatch(numeric.group(1)!, numeric.end, null, null);
  }
  final textual = _textDateAtStart.firstMatch(line);
  if (textual == null) return null;
  final value =
      '${textual.group(1)} ${textual.group(2)}${textual.group(3) == null ? '' : ' ${textual.group(3)}'}';
  return _StatementDateMatch(
    value,
    textual.end,
    textual.group(1),
    textual.group(2),
    year: textual.group(3),
  );
}

DateTime _parseFlexibleDate(
  _StatementDateMatch match,
  int? statementYear,
  String fileName,
  int line,
) {
  if (match.day == null || match.month == null) {
    final value = match.value;
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    final dmy = RegExp(
      r'^(\d{1,2})[/.-](\d{1,2})(?:[/.-](\d{2,4}))?$',
    ).firstMatch(value);
    final year = iso != null
        ? int.parse(iso.group(1)!)
        : dmy == null
        ? 0
        : dmy.group(3) == null
        ? statementYear ?? 0
        : int.tryParse(dmy.group(3)!) ?? 0;
    final month = iso != null
        ? int.parse(iso.group(2)!)
        : dmy != null
        ? int.parse(dmy.group(2)!)
        : 0;
    final day = iso != null
        ? int.parse(iso.group(3)!)
        : dmy != null
        ? int.parse(dmy.group(1)!)
        : 0;
    final date = year == 0 ? null : DateTime.utc(year, month, day);
    if (date == null ||
        date.year != year ||
        date.month != month ||
        date.day != day) {
      throw _error(fileName, line, 'data inválida');
    }
    return date;
  }
  final year = match.year == null ? statementYear : int.tryParse(match.year!);
  if (year == null) throw _error(fileName, line, 'ano ausente na data');
  final monthName = _normalize(match.month!);
  final month = switch (monthName) {
    'jan' || 'janeiro' => 1,
    'fev' || 'fevereiro' => 2,
    'mar' || 'marco' => 3,
    'abr' || 'abril' => 4,
    'mai' || 'maio' => 5,
    'jun' || 'junho' => 6,
    'jul' || 'julho' => 7,
    'ago' || 'agosto' => 8,
    'set' || 'setembro' => 9,
    'out' || 'outubro' => 10,
    'nov' || 'novembro' => 11,
    'dez' || 'dezembro' => 12,
    _ => 0,
  };
  final day = int.parse(match.day!);
  final date = DateTime.utc(year, month, day);
  if (month == 0 ||
      date.year != year ||
      date.month != month ||
      date.day != day) {
    throw _error(fileName, line, 'data inválida');
  }
  return date;
}

int? _statementYear(List<String> lines, String fileName) {
  final years = RegExp(r'\b(20\d{2})\b')
      .allMatches(lines.join(' '))
      .map((match) => int.parse(match.group(1)!))
      .toSet();
  if (years.isEmpty) {
    final fromFileName = RegExp(r'\b(20\d{2})\b').firstMatch(fileName);
    return fromFileName == null ? null : int.parse(fromFileName.group(1)!);
  }
  return years.first;
}

bool _isTableHeader(String line) {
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
  return (hasDate && hasDescription && hasAmount) || _isBalanceHeaderLine(line);
}

bool _isBalanceHeaderLine(String line) {
  final hasAmount =
      line.contains('valor') ||
      line.contains('amount') ||
      line.contains('movimento');
  return hasAmount && line.contains('saldo');
}

bool _hasSplitBalanceHeader(List<String> lines) {
  for (var amountIndex = 0; amountIndex < lines.length; amountIndex++) {
    final line = lines[amountIndex];
    final hasAmount =
        line.contains('valor') ||
        line.contains('amount') ||
        line.contains('movimento');
    if (!hasAmount || line.contains('saldo')) continue;
    for (
      var saldoIndex = amountIndex + 1;
      saldoIndex <= amountIndex + 3 && saldoIndex < lines.length;
      saldoIndex++
    ) {
      if (lines[saldoIndex].contains('saldo')) return true;
    }
  }
  return false;
}

bool _isStatementSummary(String line) =>
    line.startsWith('saldo anterior') ||
    line.startsWith('saldo inicial') ||
    line.startsWith('saldo final') ||
    line.startsWith('saldo do dia') ||
    line.startsWith('saldo total') ||
    line.startsWith('total da fatura') ||
    line.startsWith('total de ') ||
    line.startsWith('total geral') ||
    line.startsWith('total a pagar') ||
    line.startsWith('pagamento minimo') ||
    line.startsWith('subtotal') ||
    line.contains(' saldo do dia') ||
    line.contains('total de ');

String _formatDate(DateTime? date, String fileName, int line) {
  if (date == null) {
    throw _error(fileName, line, 'data da movimentação ausente');
  }
  return '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

class _StatementDateMatch {
  const _StatementDateMatch(
    this.value,
    this.end,
    this.day,
    this.month, {
    this.year,
  });

  final String value;
  final int end;
  final String? day;
  final String? month;
  final String? year;
}

List<_MoneyToken> _moneyTokens(String text) {
  final tokens = <_MoneyToken>[];
  final pattern = RegExp(
    r'(?<![\d/])([+-]\s*)?(R\$\s*)?([+-]?\s*\(?\d+(?:[.,]\d{3})*(?:,\d{2}|\.\d{2})?\)?)(?:\s*(DB|CR|D|C)\b)?',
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
    final directionStart = direction == null
        ? null
        : match.end - direction.length;
    final directionHasNoSpacing =
        direction != null &&
        directionStart! > 0 &&
        !RegExp(r'\s').hasMatch(text[directionStart - 1]);
    if (directionHasNoSpacing && !currency && !hasCents) continue;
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
      normalized.startsWith('total de ') ||
      normalized.startsWith('total de compras') ||
      normalized.startsWith('total de movimentacoes') ||
      normalized.startsWith('total geral') ||
      normalized.startsWith('total a pagar') ||
      normalized.startsWith('pagamento minimo') ||
      normalized.startsWith('saldo total') ||
      normalized.startsWith('subtotal') ||
      normalized.startsWith('data descricao valor') ||
      normalized.startsWith('data historico valor') ||
      normalized.startsWith('data de') ||
      normalized.contains('ajuda para') ||
      normalized.contains('sac,') ||
      normalized.contains('ouvidoria') ||
      normalized.contains('mercado pago instituicao') ||
      normalized.contains('servicos.') ||
      normalized.contains('serviços.');
}

bool _isPageFooter(String normalized) =>
    normalized.contains('ajuda para') ||
    normalized.contains('sac,') ||
    normalized.contains('ouvidoria') ||
    normalized.contains('mercado pago instituicao') ||
    normalized.contains('servicos.') ||
    normalized.contains('serviços.');

bool _looksLikeTransactionLabel(String normalized) =>
    normalized.contains('pix') ||
    normalized.contains('transferencia') ||
    normalized.contains('compra') ||
    normalized.contains('pagamento') ||
    normalized.contains('debito') ||
    normalized.contains('credito') ||
    normalized.contains('rendimento') ||
    normalized.contains('recarga') ||
    normalized.contains('dinheiro reservado') ||
    normalized.contains('estorno') ||
    normalized.contains('saque') ||
    normalized.contains('deposito') ||
    normalized.contains('aplicacao') ||
    normalized.contains('fatura');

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
