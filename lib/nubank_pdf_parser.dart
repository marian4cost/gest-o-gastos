import 'package:gestao_gastos/statement_reader.dart';

/// Reads Nubank account statements whose movements are grouped by daily
/// inflows/outflows. Returns null when the text does not identify this format.
///
/// Individual amounts are unsigned in this format: their direction comes from
/// the enclosing subtotal, which is reconciled before returning any rows.
List<StatementRow>? tryReadNubankPdfStatement(String text, String fileName) {
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\f', '\n')
      .split('\n');
  final normalized = _normalize(text);
  if (!(normalized.contains('nubank') ||
          normalized.contains('nu pagamentos')) ||
      !normalized.contains('movimentacoes') ||
      !normalized.contains('total de entradas') ||
      !normalized.contains('total de saidas')) {
    return null;
  }

  final sections = <_Section>[];
  final transactions = <_Transaction>[];
  final earlyAmounts = <(_Section?, _PrintedAmount, int)>[];
  final coverTotals = <int, int>{};
  final pendingCoverDirections = <int>[];
  var started = false;
  DateTime? headingDate;
  _Section? section;
  _Transaction? lastTransaction;

  for (var index = 0; index < lines.length; index++) {
    final lineNumber = index + 1;
    var raw = lines[index].trim();
    if (raw.isEmpty) continue;
    var line = _normalize(raw);
    final direction = _sectionDirection(line);
    final printedAmount = _amountAtEnd(raw);

    if (!started) {
      if (line == 'movimentacoes' || line == 'movimentacoes da conta') {
        started = true;
        continue;
      }
      if (direction != null) {
        if (printedAmount != null) {
          coverTotals[direction] = printedAmount.cents.abs();
        } else {
          pendingCoverDirections.add(direction);
        }
      } else if (_isAmountOnly(raw) &&
          printedAmount != null &&
          pendingCoverDirections.isNotEmpty) {
        coverTotals[pendingCoverDirections.removeAt(0)] = printedAmount.cents
            .abs();
      }
      continue;
    }

    // Page headers repeat the statement period, account and owner. A range is
    // never a movement date and must not change a transaction's current day.
    if (_isPeriod(line) || _isPageFurniture(line)) continue;

    final dateMatch = _dateAtStart.firstMatch(line);
    if (dateMatch != null) {
      headingDate = _parseDate(dateMatch, fileName, lineNumber);
      raw = raw.substring(dateMatch.end).trim();
      line = _normalize(raw);
      if (line.isEmpty) continue;
    }

    final rowDirection = _sectionDirection(line);
    if (rowDirection != null) {
      if (headingDate == null) {
        throw _error(fileName, lineNumber, 'subtotal sem data');
      }
      section = _Section(headingDate, rowDirection, lineNumber);
      sections.add(section);
      final amount = _amountAtEnd(raw);
      if (amount != null) {
        _checkSign(amount, rowDirection, fileName, lineNumber);
        section.subtotal = amount.cents.abs();
      }
      lastTransaction = null;
      continue;
    }

    final operation = _operationOnLine(line);
    if (operation != null) {
      if (section == null) {
        throw _error(fileName, lineNumber, 'movimentação sem subtotal diário');
      }
      if (_hasForeignCurrency(raw)) {
        throw _error(fileName, lineNumber, 'moeda diferente de BRL');
      }
      final amount = _amountAtEnd(raw);
      var description = amount == null
          ? raw
          : raw.substring(0, amount.start).trim();
      description = _completeOperationTitle(description, operation);
      final transaction = _Transaction(section, description, lineNumber);
      transactions.add(transaction);
      section.transactions.add(transaction);
      lastTransaction = transaction;
      if (amount != null) {
        // A counterparty separator can sit immediately before an unsigned
        // amount after PDF whitespace is collapsed. Only subtotal signs carry
        // reliable direction in this issuer's account-statement format.
        transaction.cents = amount.cents.abs();
      } else if (earlyAmounts.isNotEmpty &&
          identical(earlyAmounts.first.$1, section)) {
        transaction.cents = earlyAmounts.removeAt(0).$2.cents.abs();
      }
      continue;
    }

    final amount = _amountAtEnd(raw);
    if (amount != null && _isAmountOnly(raw)) {
      if (amount.sign != null) {
        // Some PDF reading orders emit a subtotal after the first operation
        // title. Keep subtotal and transaction queues independent.
        final pending = sections.where((entry) => entry.subtotal == null);
        if (pending.isEmpty) {
          throw _error(
            fileName,
            lineNumber,
            'valor sem movimentação associável',
          );
        }
        final pendingSection = pending.first;
        _checkSign(amount, pendingSection.direction, fileName, lineNumber);
        pendingSection.subtotal = amount.cents.abs();
      } else {
        final pending = transactions.where((entry) => entry.cents == null);
        if (pending.isEmpty) {
          final pendingSections = sections.where(
            (entry) => entry.subtotal == null,
          );
          if (pendingSections.isEmpty) {
            earlyAmounts.add((section, amount, lineNumber));
          } else {
            pendingSections.first.subtotal = amount.cents.abs();
          }
        } else {
          pending.first.cents = amount.cents.abs();
        }
      }
      continue;
    }

    if (lastTransaction != null) {
      _appendCounterparty(lastTransaction, raw);
    }
  }

  if (earlyAmounts.isNotEmpty) {
    throw _error(
      fileName,
      earlyAmounts.first.$3,
      'valor sem movimentação associável',
    );
  }
  if (transactions.isEmpty) {
    throw _error(fileName, 1, 'nenhuma movimentação válida encontrada');
  }
  for (final entry in sections) {
    if (entry.subtotal == null) {
      throw _error(fileName, entry.line, 'subtotal diário sem valor');
    }
    if (entry.transactions.any((transaction) => transaction.cents == null)) {
      final missing = entry.transactions.firstWhere(
        (transaction) => transaction.cents == null,
      );
      throw _error(fileName, missing.line, 'movimentação sem valor');
    }
    final sum = entry.transactions.fold<int>(
      0,
      (sum, transaction) => sum + transaction.cents!,
    );
    if (sum != entry.subtotal) {
      throw _error(
        fileName,
        entry.line,
        'movimentações não conferem com o subtotal diário',
      );
    }
  }
  for (final cover in coverTotals.entries) {
    final sum = transactions
        .where((transaction) => transaction.section.direction == cover.key)
        .fold<int>(0, (sum, transaction) => sum + transaction.cents!);
    if (sum != cover.value) {
      throw _error(
        fileName,
        1,
        'movimentações não conferem com o total do período',
      );
    }
  }

  return List.unmodifiable(
    transactions.map(
      (transaction) => StatementRow(
        date: _formatDate(transaction.section.date),
        description: transaction.description,
        cents: transaction.section.direction * transaction.cents!,
        externalId: null,
        accountKey: null,
        line: transaction.line,
        isCreditCard: false,
      ),
    ),
  );
}

final _dateAtStart = RegExp(
  r'^(\d{1,2})\s+(?:de\s+)?(jan(?:eiro)?|fev(?:ereiro)?|mar(?:co)?|abr(?:il)?|mai(?:o)?|jun(?:ho)?|jul(?:ho)?|ago(?:sto)?|set(?:embro)?|out(?:ubro)?|nov(?:embro)?|dez(?:embro)?)(?:\s+de)?\s+(\d{4})\b',
);

int? _sectionDirection(String line) {
  if (RegExp(r'(?:^|\s)total de entradas\b').hasMatch(line)) return 1;
  if (RegExp(r'(?:^|\s)total de saidas\b').hasMatch(line)) return -1;
  return null;
}

String? _operationOnLine(String line) {
  for (final operation in const [
    'transferencia enviada pelo pix',
    'transferencia recebida pelo pix',
    'compra no debito',
    'pagamento de fatura',
    'valor adicionado na conta por',
    'estorno - transferencia',
    'debito em conta',
    'credito em conta',
  ]) {
    if (line == operation || line.startsWith('$operation ')) return operation;
  }
  return null;
}

String _completeOperationTitle(String description, String operation) {
  if (operation == 'valor adicionado na conta por') {
    return 'Valor adicionado na conta por cartão de crédito';
  }
  if (operation == 'estorno - transferencia' &&
      !_normalize(description).contains('pelo pix')) {
    return 'Estorno - Transferência enviada pelo Pix';
  }
  return description.replaceAll(RegExp(r'\s+'), ' ').trim();
}

void _appendCounterparty(_Transaction transaction, String raw) {
  final line = _normalize(raw);
  if (transaction.hasCounterparty ||
      transaction.description.startsWith('Valor adicionado') ||
      line == 'pix' ||
      line == 'cartao de credito' ||
      line == 'de credito' ||
      line.contains('agencia') ||
      line.contains('conta:') ||
      line.contains('cpf') ||
      line.contains('cnpj')) {
    return;
  }
  // Only the masked-document line reliably identifies the counterparty in
  // multiline extraction. Bank/account continuation lines are not descriptions.
  if (!raw.contains('•••') && !raw.contains('***')) return;
  final name = raw.split(RegExp(r'\s+-\s+|[•*]{3}')).first.trim();
  if (name.isEmpty) return;
  transaction.description = '${transaction.description} $name';
  transaction.hasCounterparty = true;
}

bool _isPeriod(String line) => RegExp(
  r'^\d{1,2}\s+(?:de\s+)?[a-z]+\s+(?:de\s+)?\d{4}\s+a\s+\d{1,2}\b',
).hasMatch(line);

bool _isPageFurniture(String line) =>
    line.startsWith('saldo ') ||
    line.startsWith('rendimento ') ||
    line.startsWith('valores em ') ||
    line == 'movimentacoes' ||
    line.contains('tem alguma duvida') ||
    line.contains('ficou com alguma duvida') ||
    line.contains('entre em contato') ||
    line.contains('ouvidoria') ||
    line.startsWith('nu pagamentos') ||
    line.contains('nubank.com') ||
    line.contains('extrato gerado') ||
    RegExp(r'^\d+ de \d+$').hasMatch(line) ||
    RegExp(r'^\d{1,2} de [a-z]+ de \d{4}.*\d{1,2}:\d{2}').hasMatch(line);

bool _hasForeignCurrency(String value) => RegExp(
  r'US\$|\bUSD\b|\bEUR\b|€|\bGBP\b|£',
  caseSensitive: false,
).hasMatch(value);

final _moneyAtEnd = RegExp(
  r'(?<![\d.,])([+-][ \t]{0,3})?(?:R\$\s*)?([+-][ \t]{0,3})?(\d[\d.]*),(\d{2})\s*$',
  caseSensitive: false,
);

_PrintedAmount? _amountAtEnd(String line) {
  final match = _moneyAtEnd.firstMatch(line);
  if (match == null) return null;
  final digits = match.group(3)!;
  if (!RegExp(r'^\d+(?:\.\d{3})*$').hasMatch(digits)) return null;
  final firstSign = match.group(1)?.trim();
  final secondSign = match.group(2)?.trim();
  if (firstSign != null && secondSign != null) return null;
  final printedSign = firstSign ?? secondSign;
  final cents =
      int.parse(digits.replaceAll('.', '')) * 100 + int.parse(match.group(4)!);
  return _PrintedAmount(
    match.start,
    cents,
    printedSign == null
        ? null
        : printedSign == '-'
        ? -1
        : 1,
  );
}

bool _isAmountOnly(String line) {
  final amount = _amountAtEnd(line);
  return amount != null && line.substring(0, amount.start).trim().isEmpty;
}

void _checkSign(
  _PrintedAmount amount,
  int direction,
  String fileName,
  int line,
) {
  if (amount.sign != null && amount.sign != direction) {
    throw _error(
      fileName,
      line,
      'sinal do valor conflita com o subtotal diário',
    );
  }
}

DateTime _parseDate(Match match, String fileName, int line) {
  final month =
      const [
        'jan',
        'fev',
        'mar',
        'abr',
        'mai',
        'jun',
        'jul',
        'ago',
        'set',
        'out',
        'nov',
        'dez',
      ].indexOf(match.group(2)!.substring(0, 3)) +
      1;
  final day = int.parse(match.group(1)!);
  final year = int.parse(match.group(3)!);
  final date = DateTime.utc(year, month, day);
  if (month == 0 ||
      date.day != day ||
      date.month != month ||
      date.year != year) {
    throw _error(fileName, line, 'data inválida');
  }
  return date;
}

String _formatDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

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

FormatException _error(String fileName, int line, String reason) =>
    FormatException('$fileName: linha $line: $reason');

class _Section {
  _Section(this.date, this.direction, this.line);

  final DateTime date;
  final int direction;
  final int line;
  int? subtotal;
  final transactions = <_Transaction>[];
  final earlyAmounts = <(_Section?, _PrintedAmount, int)>[];
}

class _Transaction {
  _Transaction(this.section, this.description, this.line);

  final _Section section;
  String description;
  final int line;
  int? cents;
  bool hasCounterparty = false;
}

class _PrintedAmount {
  const _PrintedAmount(this.start, this.cents, this.sign);

  final int start;
  final int cents;
  final int? sign;
}
