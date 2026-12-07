import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'finance.dart' show parseMoney;

const investmentQuantityScale = 1000000;

/// Quantities use six decimal places, never binary floating point.
int? parseInvestmentQuantity(String value) {
  var text = value.trim();
  if (RegExp(r'^\d{1,3}(?:\.\d{3})+(?:,\d{1,6})?$').hasMatch(text)) {
    text = text.replaceAll('.', '');
  }
  final match = RegExp(r'^(\d{1,9})(?:[.,](\d{1,6}))?$').firstMatch(text);
  if (match == null) return null;
  return int.parse(match[1]!) * investmentQuantityScale +
      int.parse((match[2] ?? '').padRight(6, '0'));
}

String investmentQuantityLabel(int micros) {
  final whole = micros ~/ investmentQuantityScale;
  final fraction = (micros % investmentQuantityScale)
      .toString()
      .padLeft(6, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? '$whole' : '$whole,$fraction';
}

String investmentDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

bool validInvestmentDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final parsed = DateTime.tryParse(value);
  return parsed != null && investmentDate(parsed) == value;
}

String _normal(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[áàâãä]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòôõö]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _hash(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

class InvestmentDraft {
  const InvestmentDraft({
    required this.ticker,
    required this.institution,
    required this.capturedAt,
    this.quantityMicros,
    this.averagePriceCents,
    this.costCents,
    this.currentValueCents,
    this.quoteCents,
    this.resultCents,
    this.notes = const [],
  });

  final String ticker;
  final String institution;
  final String capturedAt;
  final int? quantityMicros;
  final int? averagePriceCents;
  final int? costCents;
  final int? currentValueCents;
  final int? quoteCents;
  final int? resultCents;
  final List<String> notes;

  Map<String, dynamic> get values => {
    if (quantityMicros != null) 'quantityMicros': quantityMicros,
    if (averagePriceCents != null) 'averagePriceCents': averagePriceCents,
    if (costCents != null) 'costCents': costCents,
    if (currentValueCents != null) 'currentValueCents': currentValueCents,
    if (quoteCents != null) 'quoteCents': quoteCents,
    if (resultCents != null) 'resultCents': resultCents,
  };

  List<String> get errors => [
    if (!RegExp(
      r'^[A-Z]{4}\d{1,2}(?:F)?$',
    ).hasMatch(ticker.trim().toUpperCase()))
      'Informe um código de ativo válido, como ABCD3.',
    if (institution.trim().isEmpty || institution.length > 100)
      'Informe a instituição (até 100 caracteres).',
    if (!validInvestmentDate(capturedAt)) 'Informe uma data válida.',
    if (values.isEmpty) 'Informe ao menos um dado da posição.',
    for (final field in values.entries)
      if (field.value is! int || (field.value as int).abs() > 999999999999999)
        'Valor fora do limite em ${field.key}.',
    for (final field in values.entries)
      if (field.key != 'resultCents' && (field.value as int) < 0)
        'Quantidade, preço, custo e valor não podem ser negativos.',
  ];

  List<String> get inconsistencies {
    final warnings = <String>[];
    void compareQuantity(int? unit, int? total, String label) {
      if (unit == null || total == null || quantityMicros == null) return;
      final product = BigInt.from(unit) * BigInt.from(quantityMicros!);
      final expected = ((product + BigInt.from(500000)) ~/ BigInt.from(1000000))
          .toInt();
      // Unit prices in screenshots can be rounded to the nearest cent.
      final tolerance = quantityMicros! ~/ 2000000 + 2;
      if ((expected - total).abs() > tolerance) warnings.add(label);
    }

    compareQuantity(
      averagePriceCents,
      costCents,
      'Quantidade × preço médio não confere com o custo.',
    );
    compareQuantity(
      quoteCents,
      currentValueCents,
      'Quantidade × cotação não confere com o valor atual.',
    );
    if (resultCents != null &&
        currentValueCents != null &&
        costCents != null &&
        (currentValueCents! - costCents! - resultCents!).abs() > 2) {
      warnings.add('Resultado não confere com valor atual − custo.');
    }
    return warnings;
  }

  InvestmentDraft withIdentity({String? institution, String? capturedAt}) =>
      InvestmentDraft(
        ticker: ticker,
        institution: institution ?? this.institution,
        capturedAt: capturedAt ?? this.capturedAt,
        quantityMicros: quantityMicros,
        averagePriceCents: averagePriceCents,
        costCents: costCents,
        currentValueCents: currentValueCents,
        quoteCents: quoteCents,
        resultCents: resultCents,
        notes: notes,
      );
}

/// Conservative OCR extraction: values before the first ticker are never assets.
/// Unlabelled portfolio totals and percentages are intentionally ignored.
List<InvestmentDraft> parseInvestmentCapture(
  String text, {
  required String capturedAt,
  String institution = '',
}) {
  final matches = RegExp(
    r'\b[A-Z]{4}\d{1,2}(?:F)?\b',
  ).allMatches(text).toList();
  final date = RegExp(
    r'(?:atualizado\s+em|data)\s*:?\s*(\d{2})/(\d{2})/(\d{4})',
    caseSensitive: false,
  ).firstMatch(text);
  final detectedDate = date == null
      ? capturedAt
      : '${date[3]}-${date[2]}-${date[1]}';
  final drafts = <InvestmentDraft>[];
  final money = RegExp(r'(?:[+\-−↓↑]\s*)?R\$\s*[+-]?\s*\d[\d.]*,\d{2}');
  int? amount(String value) {
    final negative = RegExp(r'[-−↓]').hasMatch(value);
    final clean = value.replaceAll(RegExp(r'[+\-−↓↑]'), '').replaceAll(' ', '');
    final parsed = parseMoney(clean);
    return parsed == null ? null : (negative ? -parsed.abs() : parsed);
  }

  for (var i = 0; i < matches.length; i++) {
    final block = text.substring(
      matches[i].end,
      i + 1 < matches.length ? matches[i + 1].start : text.length,
    );
    final lines = block
        .split(RegExp(r'[\r\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    int? field(String pattern) {
      for (var j = 0; j < lines.length; j++) {
        if (!RegExp(pattern).hasMatch(_normal(lines[j]))) continue;
        final tail = lines[j].replaceFirst(
          RegExp(r'^.*?(?=R\$|[-−↓↑]\s*R\$)'),
          '',
        );
        var found = money.firstMatch(tail);
        if (found == null && j + 1 < lines.length) {
          // Only consume an immediately adjacent standalone monetary line.
          final next = lines[j + 1];
          if (RegExp(r'^(?:[+\-−↓↑]\s*)?R\$').hasMatch(next)) {
            found = money.firstMatch(next);
          }
        }
        return found == null ? null : amount(found[0]!);
      }
      return null;
    }

    int? quantity;
    for (var j = 0; j < lines.length; j++) {
      if (!_normal(lines[j]).startsWith('quantidade')) continue;
      final rest = lines[j].replaceFirst(
        RegExp(r'^quantidade\s*:?\s*', caseSensitive: false),
        '',
      );
      quantity = parseInvestmentQuantity(rest);
      if (quantity == null && rest.isEmpty && j + 1 < lines.length) {
        quantity = parseInvestmentQuantity(lines[j + 1]);
      }
    }
    // A screenshot may place the asset's value and its signed result together.
    final firstLabel = lines.indexWhere(
      (s) => RegExp(
        r'quantidade|preco|custo|cotacao|peso|resultado|rendimento|valor atual',
      ).hasMatch(_normal(s)),
    );
    final headline = (firstLabel < 0 ? lines : lines.take(firstLabel))
        .where((line) => RegExp(r'^(?:[+\-−↓↑]\s*)?R\$').hasMatch(line))
        .join(' ');
    final headlineAmounts = money.allMatches(headline).toList();
    final current =
        field(r'^valor (?:atual|da posicao|de mercado)') ??
        (headlineAmounts.isEmpty ? null : amount(headlineAmounts.first[0]!));
    var result = field(r'^(?:resultado|rendimento|lucro|prejuizo)');
    if (result == null && headlineAmounts.length == 2) {
      final candidate = headlineAmounts[1][0]!;
      if (RegExp(r'[+\-−↓↑]').hasMatch(candidate)) result = amount(candidate);
    }
    drafts.add(
      InvestmentDraft(
        ticker: matches[i][0]!,
        institution: institution,
        capturedAt: detectedDate,
        quantityMicros: quantity,
        averagePriceCents: field(r'^preco medio'),
        costCents: field(r'^(?:custo medio|custo total|valor investido)'),
        currentValueCents: current,
        quoteCents: field(r'^cotacao'),
        resultCents: result,
        notes: [
          'Confira os campos com a imagem original.',
          if (date == null)
            'Data não identificada: confirme a data da posição.',
          if (institution.isEmpty) 'Informe a instituição.',
          if (headlineAmounts.length > 2)
            'Mais de dois valores sem rótulo: confira o valor atual.',
        ],
      ),
    );
  }
  return drafts;
}

List<Map<String, dynamic>> investmentRecords(
  Map<String, dynamic> ledger,
  String key,
) => (ledger[key] as List? ?? const [])
    .whereType<Map>()
    .map((e) => Map<String, dynamic>.from(e))
    .toList();

/// Saves evidence only. It never creates purchases, income, or expenses.
Map<String, dynamic> saveInvestmentSnapshots(
  Map<String, dynamic> ledger,
  List<InvestmentDraft> drafts, {
  required bool reviewed,
  bool acceptInconsistencies = false,
  DateTime? recordedAt,
}) {
  if (!reviewed) {
    throw const FormatException('Confira a prévia antes de salvar.');
  }
  if (drafts.isEmpty) throw const FormatException('Adicione uma posição.');
  for (final draft in drafts) {
    if (draft.errors.isNotEmpty) throw FormatException(draft.errors.first);
    if (!acceptInconsistencies && draft.inconsistencies.isNotEmpty) {
      throw const FormatException('Revise as inconsistências antes de salvar.');
    }
  }
  final positions = investmentRecords(ledger, 'investmentPositions');
  final snapshots = investmentRecords(ledger, 'investmentSnapshots');
  final known = snapshots.map((s) => s['id']).toSet();
  for (final draft in drafts) {
    final ticker = draft.ticker.trim().toUpperCase();
    final institution = draft.institution.trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final positionId = 'position_${_hash([_normal(institution), ticker])}';
    if (!positions.any((p) => p['id'] == positionId)) {
      positions.add({
        'id': positionId,
        'ticker': ticker,
        'institution': institution,
      });
    }
    final id =
        'snapshot_${_hash([positionId, draft.capturedAt, draft.values])}';
    if (!known.add(id)) continue;
    snapshots.add({
      'id': id,
      'positionId': positionId,
      'capturedAt': draft.capturedAt,
      'recordedAt': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
      ...draft.values,
      if (draft.inconsistencies.isNotEmpty) 'reviewedInconsistencies': true,
    });
  }
  return {
    ...ledger,
    'investmentPositions': positions,
    'investmentSnapshots': snapshots,
  };
}

List<Map<String, dynamic>> investmentHistory(
  Map<String, dynamic> ledger,
  String positionId,
) {
  final indexed = investmentRecords(
    ledger,
    'investmentSnapshots',
  ).indexed.where((e) => e.$2['positionId'] == positionId).toList();
  indexed.sort((a, b) {
    final date = '${a.$2['capturedAt']}'.compareTo('${b.$2['capturedAt']}');
    return date != 0 ? date : a.$1.compareTo(b.$1);
  });
  return indexed.map((e) => e.$2).toList();
}

List<Map<String, dynamic>> currentInvestmentPositions(
  Map<String, dynamic> ledger, {
  String? throughMonth,
}) {
  final result = <Map<String, dynamic>>[];
  for (final position in investmentRecords(ledger, 'investmentPositions')) {
    final history = investmentHistory(ledger, position['id'] as String)
        .where(
          (s) =>
              throughMonth == null ||
              '${s['capturedAt']}'.substring(0, 7).compareTo(throughMonth) <= 0,
        )
        .toList();
    if (history.isNotEmpty) {
      result.add({...position, ...history.last, 'positionId': position['id']});
    }
  }
  result.sort((a, b) => '${a['ticker']}'.compareTo('${b['ticker']}'));
  return result;
}
