import 'dart:math' as math;
import 'statement_reader.dart';

String _normalize(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[áàâãä]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòôõö]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ç', 'c');
const _months = [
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
];
final _money = RegExp(
  r'(?:[-−–]\s*)?R\$\s*[-−–]?\s*(?:\d{1,3}(?:\.\d{3})+|\d+),\d{2}',
);
int _cents(String value) =>
    int.parse(value.replaceAll(RegExp(r'[^\d]'), '')) *
    (RegExp('[-−–]').hasMatch(value) ? -1 : 1);

bool isNubankInvoice(String text) {
  final value = _normalize(text).replaceAll(RegExp(r'\s+'), ' ');
  return (value.contains('nubank') || value.contains('nu pagamentos')) &&
      value.contains('resumo da fatura atual') &&
      value.contains('transacoes');
}

String? nubankInvoiceDueMonth(String text) {
  if (!isNubankInvoice(text)) return null;
  final matches = RegExp(
    r'(?:data de vencimento\s*:?|^\s*fatura)\s*(\d{1,2})\s+(jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)\s+(\d{4})',
    multiLine: true,
  ).allMatches(_normalize(text));
  final dates = <String>{};
  for (final match in matches) {
    final month = _months.indexOf(match[2]!) + 1;
    final year = int.parse(match[3]!);
    final day = int.parse(match[1]!);
    final date = DateTime(year, month, day);
    if (date.day != day || date.month != month) {
      throw const FormatException('Fatura Nubank: vencimento inválido.');
    }
    dates.add('$year-${month.toString().padLeft(2, '0')}');
  }
  if (dates.length != 1) {
    throw const FormatException(
      'Fatura Nubank: confira o vencimento no PDF completo.',
    );
  }
  return dates.single;
}

int? _summaryAmount(String text, String label) {
  final normalized = _normalize(text).replaceAll('\r', '');
  final start = normalized.indexOf('resumo da fatura atual');
  if (start < 0) return null;
  final end = normalized.indexOf('proximas faturas', start);
  final summary = normalized.substring(
    start,
    end < 0 ? normalized.length : end,
  );
  final match = RegExp(
    '^\\s*$label\\s*(${_money.pattern})',
    multiLine: true,
    caseSensitive: false,
  ).firstMatch(summary);
  return match == null ? null : _cents(match[1]!);
}

int nubankInvoiceRoundingDifference(String text, List<StatementRow> rows) {
  final previous = _summaryAmount(text, 'fatura anterior');
  final payable = _summaryAmount(text, 'total a pagar');
  if (previous == null || payable == null) {
    throw const FormatException(
      'Fatura Nubank: resumo incompleto; envie o PDF completo.',
    );
  }
  return previous + rows.fold<int>(0, (sum, row) => sum + row.cents) - payable;
}

/// Dated rows are bounded by the transactions table. Explanatory financing
/// amounts and proposed future plans never become additional purchases.
List<StatementRow>? tryReadNubankInvoice(String text, String fileName) {
  final dueMonth = nubankInvoiceDueMonth(text);
  if (dueMonth == null) return null;
  final due = DateTime.parse('$dueMonth-01');
  final rows = <StatementRow>[];
  final datePattern = RegExp(
    r'^(\d{1,2})\s+(jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)(?:\s+(\d{4}))?\b',
    caseSensitive: false,
  );
  var active = false;
  var financing = false;
  String? date;
  var body = '';
  var line = 0;
  var rowFinancing = false;
  Never fail(String reason) =>
      throw FormatException('$fileName: linha $line: $reason');
  void flush() {
    if (date == null) return;
    final token = _money.firstMatch(body);
    if (token == null) fail('movimentação sem valor; confira o PDF completo');
    var description = body
        .substring(0, token.start)
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    description = description.replaceFirst(
      RegExp(r'^[^\p{L}\p{N}]*[•●·*]{4}\s*\d{4}\s*', unicode: true),
      '',
    );
    description = description
        .replaceFirst(RegExp(r'^[^\p{L}\p{N}]+', unicode: true), '')
        .trim();
    if (description.isEmpty) fail('movimentação sem descrição');
    var amount = _cents(token[0]!);
    final label = _normalize(description);
    if (label.startsWith('pagamento em ')) amount = -amount.abs();
    final own = label.startsWith('limite convertido em saldo na sua conta');
    int? principal;
    if (rowFinancing && amount > 0) {
      final detail = RegExp(
        'valor da transa[cç][aã]o de\\s*(${_money.pattern})',
        caseSensitive: false,
      ).firstMatch(body);
      if (detail != null) {
        principal = _cents(detail[1]!).abs();
        final installment = RegExp(
          r'parcela\s+(\d+)/(\d+)',
          caseSensitive: false,
        ).firstMatch(description);
        if (installment != null) {
          final number = int.parse(installment[1]!);
          final count = int.parse(installment[2]!);
          if (count < 1 || number < 1 || number > count) {
            fail('numeração de parcela inválida');
          }
          principal =
              principal ~/ count + (number <= principal % count ? 1 : 0);
        }
        if (principal > amount) {
          fail('principal da transferência maior que o lançamento');
        }
      }
    }
    if (own && principal == null) {
      fail('transferência sem detalhamento do principal');
    }
    rows.add(
      StatementRow(
        date: date!,
        description: description,
        cents: amount,
        externalId: null,
        accountKey: null,
        line: line,
        isCreditCard: true,
        ownTransfer: own,
        financedTransfer: rowFinancing && amount > 0,
        transferPrincipal: principal,
      ),
    );
    date = null;
    body = '';
  }

  final lines = text.replaceAll('\r', '\n').replaceAll('\f', '\n').split('\n');
  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i].trim();
    if (raw.isEmpty) continue;
    final label = _normalize(raw);
    if (label.startsWith('transacoes')) {
      active = true;
      continue;
    }
    if (!active) continue;
    if (label.startsWith('pagamentos e financiamentos')) {
      flush();
      financing = true;
      continue;
    }
    if (label.startsWith('em cumprimento a regulamentacao') ||
        label.startsWith('como assegurado pela resolucao')) {
      flush();
      active = false;
      continue;
    }
    if (label.startsWith('fatura ') ||
        label.contains('emissao e envio') ||
        RegExp(r'^\d+\s+de\s+\d+$').hasMatch(label)) {
      continue;
    }
    final dated = datePattern.firstMatch(label);
    if (dated != null) {
      flush();
      line = i + 1;
      final day = int.parse(dated[1]!);
      final month = _months.indexOf(dated[2]!) + 1;
      final year = dated[3] == null
          ? due.year - (month > due.month ? 1 : 0)
          : int.parse(dated[3]!);
      final parsed = DateTime(year, month, day);
      if (parsed.month != month || parsed.day != day) fail('data inválida');
      date = parsed.toIso8601String().substring(0, 10);
      rowFinancing = financing;
      body = raw.substring(dated.end).trim();
    } else if (date != null) {
      body += ' $raw';
    }
  }
  flush();
  if (rows.isEmpty) fail('nenhuma movimentação encontrada');
  final difference = nubankInvoiceRoundingDifference(text, rows);
  // The issuer's individual financing amounts may differ from its summary by
  // one or two cents. Preserve rows and expose this small difference in the UI.
  if (math.max(difference, -difference) > 2) {
    fail('lançamentos não conferem com o resumo da fatura');
  }
  return rows;
}
