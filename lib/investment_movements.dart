/// Non-destructive classification of ledger cash movements into investments.
/// Values, signs, IDs, categories and import identity are never rewritten.
bool isInvestmentEntry(Map<String, dynamic> entry) =>
    investmentGroupOf(entry) != null;

/// The investment subgroup, including for older entries without metadata.
/// A wallet name, a generic Pix, or employment income is not enough evidence.
String? investmentGroupOf(Map<String, dynamic> entry) {
  final manual = entry['investmentClassification'] == 'manual';
  if (manual && entry['accountGroup'] != 'investment') return null;
  final explicitGroup = entry['investmentGroup'];
  if (explicitGroup == 'reserve' || explicitGroup == 'portfolio') {
    return explicitGroup as String;
  }
  if (manual) return 'portfolio';
  final description = _normalize(entry['description']);
  final inferredGroup = _groupFromDescription(description);
  if (inferredGroup != null) return inferredGroup;
  return entry['accountGroup'] == 'investment' ? 'portfolio' : null;
}

/// Returns a classified copy; existing business fields and metadata survive.
/// Explicit investment subgroup/kind selections take priority over inference.
Map<String, dynamic> classifyInvestmentEntry(Map<String, dynamic> entry) {
  final result = Map<String, dynamic>.from(entry);
  final group = investmentGroupOf(entry);
  if (group == null) return result;
  result['accountGroup'] = 'investment';
  result['investmentGroup'] = group;
  final existingKind = entry['investmentKind'];
  if (existingKind == null || existingKind.toString().trim().isEmpty) {
    final kind = _kindFromDescription(_normalize(entry['description']));
    if (kind != null) result['investmentKind'] = kind;
  }
  return result;
}

/// Classifies existing entries while retaining all other ledger collections,
/// unknown fields, duplicate occurrences and their original ordering.
Map<String, dynamic> classifyLedgerInvestments(Map<String, dynamic> ledger) {
  final next = Map<String, dynamic>.from(ledger);
  final entries = ledger['entries'];
  if (entries is List) {
    next['entries'] = entries
        .map(
          (entry) => entry is Map
              ? classifyInvestmentEntry(Map<String, dynamic>.from(entry))
              : entry,
        )
        .toList();
  }
  return next;
}

String? _groupFromDescription(String text) {
  // Match bank movement labels, rather than names of shops or Pix parties.
  // For example, "Pix recebido Caixinha da Ana" remains ordinary income.
  if (RegExp(
    r'^(salarios?|folha de pagamento|pro labore|honorarios|rendimentos? do trabalho|renda do trabalho)\b',
  ).hasMatch(text)) {
    return null;
  }
  if (RegExp(r'^dinheiro (reservad[oa]|resgatad[oa])\b').hasMatch(text) ||
      RegExp(r'^reserva (de emergencia|financeira)$').hasMatch(text)) {
    return 'reserve';
  }
  final reserve = RegExp(r'\b(caixinhas?|porquinhos?|cofrinhos?|reservas?)\b');
  if (reserve.hasMatch(text) && _hasInvestmentAction(text)) return 'reserve';

  final instrument = RegExp(
    r'\b(cdb|rdb|lci|lca|poupanca|tesouro (direto|selic|ipca|prefixado)|fundos? de investimento|renda fixa|investimentos?|acoes|fiis?|etfs?)\b',
  );
  if (instrument.hasMatch(text) && _hasInvestmentAction(text)) {
    return 'portfolio';
  }
  // Common standalone account-statement labels are unambiguous. Arbitrary
  // occurrences of "aplicação" (for example a paid service) do not match.
  if (RegExp(
    r'^(aplicacao|resgate)( (automatic[oa]|financeir[oa]|de aplicacao|de investimento|de investimentos|automatic[oa] de aplicacao))*$',
  ).hasMatch(text)) {
    return 'portfolio';
  }
  if (RegExp(
    r'^rendimentos?( (liquidos?|brutos?|automaticos?|de aplicacao|da aplicacao|de investimentos?|dos investimentos|da conta|de conta))*$',
  ).hasMatch(text)) {
    return 'portfolio';
  }
  return null;
}

bool _hasInvestmentAction(String text) => RegExp(
  r'\b(aportes?|aplicacao|aplicacoes|aplicad[oa]s?|resgates?|resgatad[oa]s?|retiradas?|retirad[oa]s?|depositos?|depositad[oa]s?|rendimentos?|rentabilidade|dividendos?|proventos?|juros|jcp|dinheiro guardado|dinheiro reservado)\b',
).hasMatch(text);

String? _kindFromDescription(String text) {
  if (RegExp(
    r'\b(resgates?|resgatad[oa]s?|retiradas?|retirad[oa]s?|saques?|desinvestimento)\b',
  ).hasMatch(text)) {
    return 'redemption';
  }
  if (RegExp(
    r'\b(rendimentos?|rentabilidade|dividendos?|proventos?|juros|jcp)\b',
  ).hasMatch(text)) {
    return 'yield';
  }
  if (RegExp(
    r'\b(aportes?|aplicacao|aplicacoes|aplicad[oa]s?|depositos?|depositad[oa]s?|guardad[oa]s?|reservad[oa]s?)\b',
  ).hasMatch(text)) {
    return 'contribution';
  }
  return null;
}

String _normalize(Object? value) => (value ?? '')
    .toString()
    .toLowerCase()
    .replaceAll(RegExp('[áàâãä]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòôõö]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ');
