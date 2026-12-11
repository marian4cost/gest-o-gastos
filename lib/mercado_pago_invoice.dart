import 'statement_reader.dart';

String _normalize(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[áàãâä]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòõôö]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// The credit-card PDF is distinct from Mercado Pago's account statement.
bool isMercadoPagoInvoice(String text) {
  final value = _normalize(text);
  return RegExp(r'mercado\s*pago').hasMatch(value) &&
      value.contains('resumo da fatura') &&
      value.contains('detalhes de consumo');
}

/// Purchases may precede the due month, including the previous calendar year.
String? mercadoPagoInvoiceDueMonth(String text) {
  if (!isMercadoPagoInvoice(text)) return null;
  final dates = RegExp(
    r'(?:vencimento\s*:?|vence em)\s*(\d{2})/(\d{2})/(\d{4})',
  ).allMatches(_normalize(text));
  final months = <String>{};
  for (final match in dates) {
    final day = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final year = int.parse(match[3]!);
    final date = DateTime(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      throw const FormatException('Fatura Mercado Pago: vencimento inválido.');
    }
    months.add('${match[3]}-${match[2]}');
  }
  if (months.length != 1) {
    throw const FormatException(
      'Fatura Mercado Pago: confira o vencimento no PDF completo.',
    );
  }
  return months.single;
}

/// Reads only the consumption table. Card sections share one logical invoice;
/// payments/credits are negative, charges positive, irrespective of print signs.
List<StatementRow>? tryReadMercadoPagoInvoice(String text, String fileName) {
  final dueMonth = mercadoPagoInvoiceDueMonth(text);
  if (dueMonth == null) return null;
  final due = DateTime.parse('$dueMonth-01');
  final rows = <StatementRow>[];
  final lines = text.replaceAll('\r', '\n').split('\n');
  final money = RegExp(
    r'(?:-\s*)?R\$\s*-?\s*(?:\d{1,3}(?:\.\d{3})+|\d+),\d{2}',
  );
  final date = RegExp(r'^(\d{2})/(\d{2})(?:/(\d{4}))?(?=\s|$)');
  var active = false;
  var cardSection = false;
  var sectionSum = 0;
  var sectionCount = 0;
  var sectionTotal = false;
  var pending = '';
  String? pendingDate;
  var pendingLine = 0;
  var totalPending = false;

  Never fail(int line, String reason) =>
      throw FormatException('$fileName: linha $line: $reason');
  int cents(String value) {
    final digits = value.replaceAll(RegExp(r'[^\d]'), '');
    return int.parse(digits) * (value.contains('-') ? -1 : 1);
  }

  void finishSection(int line) {
    if (pendingDate != null || totalPending) {
      fail(line, 'movimentação ou subtotal incompleto; confira o PDF completo');
    }
    if (cardSection && sectionCount > 0 && !sectionTotal) {
      fail(line, 'subtotal do cartão ausente; confira o PDF completo');
    }
  }

  void takeTotal(int value, int line) {
    if (!cardSection || sectionTotal || value != sectionSum) {
      fail(line, 'subtotal do cartão não confere com as compras e créditos');
    }
    sectionTotal = true;
    totalPending = false;
  }

  void takeMovement(String value, int line) {
    final tokens = money.allMatches(value).toList();
    if (tokens.isEmpty) {
      pending = '$pending $value'.trim();
      return;
    }
    if (tokens.length != 1) fail(line, 'valor de movimentação ambíguo');
    final match = tokens.single;
    final description =
        '$pending ${value.substring(0, match.start)} '
                '${value.substring(match.end)}'
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
    if (description.isEmpty) fail(line, 'movimentação sem descrição');
    var amount = cents(match[0]!);
    final label = _normalize(description);
    if (RegExp(
      r'pagamento (?:da|de) fatura|estorno|devolucao|credito devolvido',
    ).hasMatch(label)) {
      amount = -amount.abs();
    }
    rows.add(
      StatementRow(
        date: pendingDate!,
        description: description,
        cents: amount,
        externalId: null,
        accountKey: null,
        line: pendingLine,
        isCreditCard: true,
      ),
    );
    if (cardSection) {
      sectionSum += amount;
      sectionCount++;
    }
    pendingDate = null;
    pending = '';
  }

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i].trim();
    final label = _normalize(raw);
    if (label.isEmpty) continue;
    if (label == 'detalhes de consumo') {
      active = true;
      continue;
    }
    if (!active) continue;
    if (RegExp(
      r'^(seu cartao de credito|opcoes de pagamento|lancamentos futuros|compras internacionais)',
    ).hasMatch(label)) {
      finishSection(i + 1);
      break;
    }
    if (RegExp(r'^cartao\b').hasMatch(label)) {
      finishSection(i + 1);
      cardSection = true;
      sectionSum = 0;
      sectionCount = 0;
      sectionTotal = false;
      continue;
    }
    if (label == 'movimentacoes na fatura' ||
        label == 'data' ||
        label == 'movimentacoes' ||
        label == 'valor em r\$' ||
        RegExp(r'^data\s+movimentacoes\b').hasMatch(label) ||
        label.startsWith('vencimento:')) {
      continue;
    }
    if (label == 'total' || label.startsWith('total r\$')) {
      if (totalPending) fail(i + 1, 'subtotal repetido');
      final tokens = money.allMatches(raw).toList();
      if (tokens.length > 1) fail(i + 1, 'subtotal ambíguo');
      if (tokens.isNotEmpty && pendingDate == null) {
        takeTotal(cents(tokens.single[0]!), i + 1);
      } else {
        // Plain extraction may place "Total" before the last row's value.
        if (tokens.isNotEmpty) {
          fail(i + 1, 'compra incompleta antes do subtotal');
        }
        totalPending = true;
      }
      continue;
    }
    final dated = date.firstMatch(raw);
    if (dated != null) {
      if (pendingDate != null || totalPending || sectionTotal) {
        fail(i + 1, 'sequência incompleta ou movimentação após subtotal');
      }
      final day = int.parse(dated[1]!);
      final month = int.parse(dated[2]!);
      final year = dated[3] == null
          ? due.year - (month > due.month ? 1 : 0)
          : int.parse(dated[3]!);
      final parsed = DateTime(year, month, day);
      if (parsed.year != year || parsed.month != month || parsed.day != day) {
        fail(i + 1, 'data de movimentação inválida');
      }
      pendingDate = parsed.toIso8601String().substring(0, 10);
      pendingLine = i + 1;
      takeMovement(raw.substring(dated.end).trim(), i + 1);
    } else if (pendingDate != null) {
      takeMovement(raw, i + 1);
    } else if (totalPending) {
      final token = money.firstMatch(raw);
      if (token == null || token[0]!.trim() != raw) {
        fail(i + 1, 'subtotal inválido');
      }
      takeTotal(cents(token[0]!), i + 1);
    } else if (money.hasMatch(raw)) {
      fail(i + 1, 'valor sem movimentação ou subtotal associado');
    }
  }
  finishSection(lines.length);
  if (rows.isEmpty) fail(1, 'nenhuma movimentação encontrada na fatura');
  return rows;
}
