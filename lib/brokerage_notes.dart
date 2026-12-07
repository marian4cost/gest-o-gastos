import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'finance.dart' show parseMoney;

const _unchanged = Object();

/// A reviewable summary, never a trade or a position. A signed settlement
/// amount does not identify purchases, sales, quantities or income by asset.
class BrokerageNoteDraft {
  const BrokerageNoteDraft({
    this.institution = '',
    this.operationDate,
    this.settlementDate,
    this.settlementCents,
    this.papers = const [],
    this.partial = false,
    this.type = 'summary',
    this.notes = const [],
  });

  final String institution;
  final String? operationDate;
  final String? settlementDate;
  final int? settlementCents;
  final List<String> papers;
  final bool partial;
  final String type;
  final List<String> notes;

  List<String> get errors => [
    if (institution.trim().isEmpty || institution.length > 100)
      'Informe a instituição (até 100 caracteres).',
    if (type != 'summary' && type != 'rental') 'Selecione o tipo de resumo.',
    if (type == 'summary' && !_validDate(operationDate))
      'Informe uma data de operação válida.',
    if (operationDate != null && !_validDate(operationDate) && type == 'rental')
      'Corrija a data de operação ou deixe-a vazia.',
    if (!_validDate(settlementDate)) 'Informe uma data de liquidação válida.',
    if (_validDate(operationDate) &&
        _validDate(settlementDate) &&
        settlementDate!.compareTo(operationDate!) < 0)
      'A liquidação não pode ser anterior à operação.',
    if (settlementCents == null)
      'Informe o valor líquido da liquidação com o sinal correto.',
    if (settlementCents != null && settlementCents!.abs() > 999999999999999)
      'O valor da liquidação está fora do limite.',
    if (papers.isEmpty) 'Informe ao menos um papel com código completo.',
    if (papers.any((paper) => !_ticker.hasMatch(paper.trim().toUpperCase())))
      'Use somente códigos completos de papéis; não complete trechos cortados.',
  ];

  BrokerageNoteDraft copyWith({
    String? institution,
    Object? operationDate = _unchanged,
    Object? settlementDate = _unchanged,
    Object? settlementCents = _unchanged,
    List<String>? papers,
    bool? partial,
    String? type,
    List<String>? notes,
  }) => BrokerageNoteDraft(
    institution: institution ?? this.institution,
    operationDate: identical(operationDate, _unchanged)
        ? this.operationDate
        : operationDate as String?,
    settlementDate: identical(settlementDate, _unchanged)
        ? this.settlementDate
        : settlementDate as String?,
    settlementCents: identical(settlementCents, _unchanged)
        ? this.settlementCents
        : settlementCents as int?,
    papers: papers ?? this.papers,
    partial: partial ?? this.partial,
    type: type ?? this.type,
    notes: notes ?? this.notes,
  );
}

final _ticker = RegExp(r'^[A-Z]{4}\d{1,2}F?$');
final _paperTokens = RegExp(r'\b[A-Z]{4}\d{1,2}F?\b');
final _titles = RegExp(r'\b(bovespa|aluguel)\b');
final _amountLabel = RegExp(r'\bvalor\s+(?:da|de)\s+liquidacao\b');
final _paperLabel = RegExp(r'\bpapeis\b');
final _operationLabel = RegExp(r'\bdata\s+(?:da|de)\s+operacao\b');
final _settlementLabel = RegExp(r'\bdata\s+(?:da|de)\s+liquidacao\b');
final _dateTokens = RegExp(r'\b(?:\d{1,2}/\d{1,2}/\d{4}|\d{4}-\d{2}-\d{2})\b');
final _amountTokens = RegExp(
  r'(?<![\d/])(?:[+-]\s*)?(?:r\s*\$\s*)?(?:[+-]\s*)?(?:\d{1,3}(?:[. ]\d{3})+|\d+)[,.]\d{2}(?!\d)(?:\s*[cd]\b)?',
);

/// Reads visible Bovespa/Aluguel cards from OCR text. Every recognized card
/// produces a draft, including incomplete cards requiring manual correction.
/// Missing rental operation dates remain null, and truncated paper names are
/// never guessed. Headers/search examples before the cards are ignored.
List<BrokerageNoteDraft> readBrokerageNotes(
  String text, {
  required String institution,
}) {
  final normalized = _normal(text);
  final titles = _titles.allMatches(normalized).toList();
  if (titles.isEmpty) {
    throw const FormatException(
      'Não foi possível identificar um resumo Bovespa ou Aluguel. Revise a imagem ou preencha a nota manualmente.',
    );
  }
  final drafts = <BrokerageNoteDraft>[];
  for (var i = 0; i < titles.length; i++) {
    final title = titles[i];
    var block = normalized.substring(
      title.end,
      i + 1 < titles.length ? titles[i + 1].start : normalized.length,
    );
    final details = RegExp(r'\bdetalhes\b').firstMatch(block);
    if (details != null) block = block.substring(0, details.start);
    block = block.replaceAll(
      RegExp(
        r'^\s*(segunda|terca|quarta|quinta|sexta|sabado|domingo)(?:[ -]feira)?[^\n]*',
        multiLine: true,
      ),
      '',
    );
    final type = title.group(1) == 'aluguel' ? 'rental' : 'summary';
    final amountLabel = _amountLabel.firstMatch(block);
    final amounts = amountLabel == null
        ? <RegExpMatch>[]
        : _amountTokens.allMatches(block).toList();
    final amount = amounts.length == 1
        ? _money(amounts.single.group(0)!)
        : null;
    final paperLabel = _paperLabel.firstMatch(block);
    final papers = paperLabel == null
        ? <String>[]
        : _paperTokens
              .allMatches(block.toUpperCase())
              .map((match) => match.group(0)!)
              .toSet()
              .toList();
    final dates = _readDates(block);
    final partial =
        RegExp(r'\.{2,}|…').hasMatch(block) ||
        amount == null ||
        papers.isEmpty ||
        !_validDate(dates.settlement) ||
        (dates.operation != null && !_validDate(dates.operation)) ||
        (type == 'summary' && !_validDate(dates.operation));
    drafts.add(
      BrokerageNoteDraft(
        institution: institution.trim(),
        operationDate: dates.operation,
        settlementDate: dates.settlement,
        settlementCents: amount,
        papers: papers,
        partial: partial,
        type: type,
        notes: [
          'Resumo de liquidação; não identifica compras, vendas ou quantidades.',
          if (partial)
            'Resumo parcial. Confira os campos e os papéis visíveis.',
        ],
      ),
    );
  }
  return drafts;
}

/// Saves reviewed summaries in their own collection. It never creates ledger
/// entries, changes investment positions or interprets a net amount as income.
/// Normalized identities make reimporting the same summary idempotent.
Map<String, dynamic> saveBrokerageNotes(
  Map<String, dynamic> ledger,
  List<BrokerageNoteDraft> drafts, {
  required bool reviewed,
}) {
  if (!reviewed) {
    throw const FormatException('Revise os resumos antes de salvar.');
  }
  if (drafts.isEmpty || drafts.any((draft) => draft.errors.isNotEmpty)) {
    throw const FormatException(
      'Há um resumo incompleto ou inválido. Revise os campos indicados antes de salvar.',
    );
  }
  final existing = ledger['investmentNotes'];
  if (existing != null &&
      (existing is! List || existing.any((note) => note is! Map))) {
    throw const FormatException('A coleção de notas existente está inválida.');
  }
  final next = Map<String, dynamic>.from(jsonDecode(jsonEncode(ledger)) as Map);
  final notes = next.putIfAbsent('investmentNotes', () => <dynamic>[]) as List;
  final ids = notes.whereType<Map>().map((note) => note['id']).toSet();
  final recordedAt = DateTime.now().toUtc().toIso8601String();
  for (final draft in drafts) {
    final institution = draft.institution.trim().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    final papers = draft.papers
        .map((paper) => paper.trim().toUpperCase())
        .toSet()
        .toList();
    final identityPapers = [...papers]..sort();
    final identity = [
      _normal(institution).replaceAll(RegExp(r'\s+'), ' '),
      draft.type,
      draft.operationDate,
      draft.settlementDate,
      draft.settlementCents,
      identityPapers,
    ];
    final id = 'brokerage-${sha256.convert(utf8.encode(jsonEncode(identity)))}';
    if (!ids.add(id)) continue;
    notes.add({
      'id': id,
      'institution': institution,
      'operationDate': draft.operationDate,
      'settlementDate': draft.settlementDate,
      'settlementCents': draft.settlementCents,
      'papers': papers,
      'partial': draft.partial,
      'type': draft.type,
      'recordedAt': recordedAt,
    });
  }
  return next;
}

({String? operation, String? settlement}) _readDates(String text) {
  final events = <({int start, int end, String? field, String? date})>[
    for (final match in _operationLabel.allMatches(text))
      (start: match.start, end: match.end, field: 'operation', date: null),
    for (final match in _settlementLabel.allMatches(text))
      (start: match.start, end: match.end, field: 'settlement', date: null),
    for (final match in _dateTokens.allMatches(text))
      (
        start: match.start,
        end: match.end,
        field: null,
        date: _isoDate(match[0]!),
      ),
  ]..sort((a, b) => a.start.compareTo(b.start));
  final values = <String, String?>{};
  final pending = <String>[];
  final preceding = <({int end, String date})>[];
  for (final event in events) {
    if (event.field != null) {
      final sameLine = preceding
          .where(
            (date) => !text.substring(date.end, event.start).contains('\n'),
          )
          .toList();
      if (pending.isEmpty && sameLine.isNotEmpty) {
        final date = sameLine.first;
        values[event.field!] = date.date;
        preceding.remove(date);
      } else {
        pending.add(event.field!);
      }
    } else if (pending.isNotEmpty) {
      values[pending.removeAt(0)] = event.date;
    } else if (event.date != null) {
      preceding.add((end: event.end, date: event.date!));
    }
  }
  final labels = events.where((event) => event.field != null).toList();
  final dates = events.where((event) => event.date != null).toList();
  // Some OCR engines emit an entire row of values before the row of labels.
  // Pair by column order only when there are exactly as many labeled fields
  // as dates, so a neighboring day header can never fill a missing date.
  if (pending.isNotEmpty && labels.length == dates.length) {
    for (var i = 0; i < labels.length; i++) {
      values[labels[i].field!] = dates[i].date;
    }
  }
  for (final field in ['operation', 'settlement']) {
    if (labels.where((label) => label.field == field).length > 1) {
      values[field] = null;
    }
  }
  return (operation: values['operation'], settlement: values['settlement']);
}

int? _money(String text) {
  final debit = RegExp(r'\bd\s*$').hasMatch(text);
  final negative = text.contains('-') || debit;
  final positive = text.contains('+') || RegExp(r'\bc\s*$').hasMatch(text);
  if (negative && positive) return null;
  final digits = text.replaceAll(RegExp(r'[^0-9,.]'), '');
  final parsed = parseMoney(digits);
  return parsed == null
      ? null
      : negative
      ? -parsed
      : parsed;
}

String _isoDate(String value) {
  if (!value.contains('/')) return value;
  final parts = value.split('/');
  return '${parts[2]}-${parts[1].padLeft(2, '0')}-${parts[0].padLeft(2, '0')}';
}

bool _validDate(String? value) {
  if (value == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    return false;
  }
  final parsed = DateTime.tryParse(value);
  return parsed != null &&
      '${parsed.year.toString().padLeft(4, '0')}-'
              '${parsed.month.toString().padLeft(2, '0')}-'
              '${parsed.day.toString().padLeft(2, '0')}' ==
          value;
}

String _normal(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[áàâãä]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòôõö]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp('[−–—]'), '-')
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n');
