import 'dart:math' as math;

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

/// The profile identity is injected for analysis and is never saved in ledger
/// backups. Changing the profile immediately changes this comparison.
Map<String, dynamic> analysisLedgerForProfile(
  Map<String, dynamic> ledger,
  String name,
) => {...ledger, '_profileName': name};

List<String> ownTransferNames(Map<String, dynamic> ledger) {
  final profile = ledger['_profileName'];
  return [
    if (profile is String &&
        _normalize(profile).split(' ').length >= 2 &&
        _normalize(profile).length >= 8)
      profile,
    ...(ledger['ownTransferNames'] as List? ?? []).whereType<String>(),
  ];
}

/// Only full names explicitly provided by the user identify a counterparty.
/// A document's holder and the profile's default first name are not aliases.
List<String> validateOwnTransferNames(String input) {
  final unique = <String, String>{};
  for (final line in input.split('\n')) {
    final name = line.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) continue;
    final normalized = _normalize(name);
    if (normalized.split(' ').length < 2 ||
        normalized.length < 8 ||
        name.length > 120) {
      throw const FormatException('Informe seu nome completo, um por linha.');
    }
    unique[normalized] = name;
  }
  if (unique.length > 10) {
    throw const FormatException('Use no máximo dez nomes.');
  }
  return unique.values.toList();
}

bool isOwnTransfer(
  Map<String, dynamic> entry, {
  Iterable<String> names = const [],
}) {
  if (entry['ownTransfer'] is bool) return entry['ownTransfer'] == true;
  final text = _normalize(entry['description']);
  if (RegExp(
        r'\b(transferencia entre (minhas )?contas|transferencia propria|mesma titularidade|conta propria)\b',
      ).hasMatch(text) ||
      text.startsWith('limite convertido em saldo na sua conta')) {
    return true;
  }
  final raw = (entry['description'] ?? '').toString();
  final prefix = RegExp(
    r'^(?:transfer[eê]ncia (?:enviada|recebida)(?: pelo pix)?|pix(?: no cr[eé]dito| enviado| recebido)?)(?:\s*[-–:]\s*|\s+)',
    caseSensitive: false,
  );
  final match = prefix.firstMatch(raw);
  if (match == null && entry['financedTransfer'] != true) return false;
  var recipient = match == null ? raw : raw.substring(match.end);
  recipient = recipient.replaceFirst(RegExp(r'^\s*[-–:]\s*'), '');
  recipient = recipient.split(RegExp(r'\s+[-–]\s+|[|;]')).first;
  final candidate = _normalize(recipient);
  return names.any(
    (name) => _normalize(name) == candidate && candidate.split(' ').length >= 2,
  );
}

/// Excludes the transferred principal while keeping financing charges as an
/// expense. This does not change the purchase or the debt in its invoice.
int consumptionAmount(
  Map<String, dynamic> entry,
  int amount, {
  Iterable<String> names = const [],
  int installmentNumber = 1,
}) {
  if (!isOwnTransfer(entry, names: names)) return amount;
  final total = (entry['amount'] as num?)?.toInt() ?? amount;
  final principal = (entry['transferPrincipal'] as num?)?.toInt() ?? total;
  final count = math.max(1, (entry['count'] as num?)?.toInt() ?? 1);
  final part =
      principal ~/ count + (installmentNumber <= principal % count ? 1 : 0);
  return math.max(0, amount - math.min(amount, math.max(0, part)));
}
