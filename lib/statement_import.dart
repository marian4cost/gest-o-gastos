import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'finance.dart';
import 'statement_reader.dart';

/// A row presented in the review screen before an imported statement is saved.
class StatementImportItem {
  const StatementImportItem({
    required this.id,
    required this.description,
    required this.date,
    required this.cents,
    required this.kind,
    required this.note,
    required this.selectable,
    this.record,
  });

  final String id;
  final String description;
  final String date;
  final int cents;
  final String kind;
  final String note;
  final bool selectable;
  final Map<String, dynamic>? record;
}

/// A validated, local-only import preview. Applying the selection creates a
/// fresh ledger and never modifies the caller's map or its nested records.
class StatementImportPlan {
  const StatementImportPlan({
    required this.items,
    required this.outsidePeriod,
    required this.source,
  });

  final List<StatementImportItem> items;
  final int outsidePeriod;
  final Map<String, dynamic> source;

  Map<String, dynamic> apply(Set<String> selectedIds) {
    final next = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(source)) as Map<String, dynamic>,
    );
    for (final key in ['cards', 'entries', 'purchases', 'payments']) {
      next.putIfAbsent(key, () => <dynamic>[]);
    }

    next.remove('_profileName');
    final entries = next['entries'] as List;
    final purchases = next['purchases'] as List;
    final selectedItems = items.where(
      (item) => selectedIds.contains(item.id) && item.selectable,
    );
    for (final item in selectedItems) {
      final record = item.record;
      if (record == null) continue;
      final collection = item.kind == 'purchase' ? purchases : entries;
      if (!collection.any(
        (value) => value is Map && value['id'] == record['id'],
      )) {
        collection.add(Map<String, dynamic>.from(record));
      }
    }
    return next;
  }
}

/// Builds a reviewable preview for an account statement or a card invoice.
///
/// Account statement signs are preserved: positive values become settled
/// income and negative values become settled expenses. For invoices,
/// [positiveCardCharges] selects which sign represents purchases in the
/// supplied invoice. Each imported invoice charge is stored as one purchase
/// in that invoice month; installment schedules are never inferred.
StatementImportPlan planStatementImport(
  List<StatementRow> rows,
  Map<String, dynamic> ledger, {
  required String from,
  required String to,
  String? cardId,
  String? billMonth,
  bool positiveCardCharges = false,
  String? sourceName,
}) {
  _validatePeriod(from, to);
  _validateLedgerCollections(ledger);
  final invoice = cardId != null;
  if (invoice) {
    if (cardId.trim().isEmpty) {
      throw const FormatException('Selecione um cartão válido.');
    }
    if (!_validMonth(billMonth)) {
      throw const FormatException('Informe a fatura no formato AAAA-MM.');
    }
    final cards = _records(ledger['cards']);
    if (!cards.any((card) => card['id'] == cardId)) {
      throw const FormatException('O cartão selecionado não existe.');
    }
  } else if (billMonth != null) {
    throw const FormatException(
      'A fatura só pode ser indicada ao importar um extrato de cartão.',
    );
  }

  final oldEntries = _records(ledger['entries']);
  final oldPurchases = _records(ledger['purchases']);
  final invoiceItems = invoice
      ? statements(ledger)
            .where(
              (statement) =>
                  statement.month == billMonth &&
                  statement.card['id'] == cardId,
            )
            .expand((statement) => statement.items)
            .toList()
      : const <Installment>[];
  final items = <StatementImportItem>[];
  final duplicateOrdinals = <String, int>{};
  final seenIds = <String>{};
  final periodRows = <StatementRow>[];
  var outsidePeriod = 0;

  for (final row in rows) {
    _validateRow(row);
    if (row.date.compareTo(from) < 0 || row.date.compareTo(to) > 0) {
      outsidePeriod++;
    } else {
      periodRows.add(row);
    }
  }

  final sourceFormat = switch (sourceName?.toLowerCase().split('.').last) {
    'csv' => 'CSV',
    'pdf' => 'PDF',
    'ofx' => 'OFX',
    _ => 'Extrato',
  };

  for (final row in periodRows) {
    final description = row.description.trim();
    final transferData = <String, dynamic>{
      'description': description,
      if (row.ownTransfer) 'ownTransfer': true,
      if (row.financedTransfer) 'financedTransfer': true,
      if (row.transferPrincipal != null)
        'transferPrincipal': row.transferPrincipal,
    };
    final ownTransfer = isOwnTransfer(
      transferData,
      names: ownTransferNames(ledger),
    );
    final normalized = _normalize(description);
    final externalId = row.externalId?.trim() ?? '';
    final fingerprint = [
      invoice
          ? 'invoice:$cardId:$billMonth'
          : 'account:${row.accountKey ?? '?'}',
      row.date,
      normalized,
      row.cents,
    ].join('|');
    final ordinal = duplicateOrdinals.update(
      fingerprint,
      (value) => value + 1,
      ifAbsent: () => 0,
    );
    final id = _stableId(invoice ? 'invoice' : 'account', [
      cardId ?? '',
      if (externalId.isEmpty) billMonth ?? '',
      row.accountKey ?? '',
      externalId,
      if (externalId.isEmpty) ...[fingerprint, '$ordinal'],
    ]);

    if (!seenIds.add(id)) {
      items.add(
        StatementImportItem(
          id: '$id-repeat-${row.line}',
          description: description,
          date: row.date,
          cents: row.cents,
          kind: 'duplicate',
          note: 'Identificador repetido no próprio extrato; confira o arquivo.',
          selectable: false,
        ),
      );
      continue;
    }

    if (row.cents == 0 || (row.isCreditCard && !invoice)) {
      items.add(
        StatementImportItem(
          id: id,
          description: description,
          date: row.date,
          cents: row.cents,
          kind: 'review',
          note: row.cents == 0
              ? 'Valor zero: revise manualmente.'
              : 'Use Fatura de cartão para importar este arquivo.',
          selectable: false,
        ),
      );
      continue;
    }

    if (invoice) {
      final purchaseMatchCount = invoiceItems
          .where(
            (installment) =>
                installment.purchase['date'] == row.date &&
                _normalize(installment.purchase['description']) == normalized &&
                installment.amount == row.cents.abs(),
          )
          .length;
      final priorImportCount = oldPurchases
          .where((purchase) => purchase['statementImportId'] == id)
          .length;
      if (_looksLikeCardPayment(description) ||
          row.cents.sign != (positiveCardCharges ? 1 : -1)) {
        items.add(
          StatementImportItem(
            id: id,
            description: description,
            date: row.date,
            cents: row.cents,
            kind: 'review',
            note: _looksLikeCardPayment(description)
                ? 'Pagamento de fatura: registre em Gastos → Cartão para evitar duplicidade.'
                : 'Crédito, estorno ou sinal inesperado: revise manualmente.',
            selectable: false,
          ),
        );
        continue;
      }
      if (monthOf(row.date).compareTo(billMonth!) > 0) {
        items.add(
          StatementImportItem(
            id: id,
            description: description,
            date: row.date,
            cents: row.cents,
            kind: 'review',
            note:
                'A fatura selecionada é anterior ao mês da compra. Revise o ciclo manualmente.',
            selectable: false,
          ),
        );
        continue;
      }
      if (priorImportCount > 0 || ordinal < purchaseMatchCount) {
        items.add(
          StatementImportItem(
            id: id,
            description: description,
            date: row.date,
            cents: row.cents,
            kind: 'duplicate',
            note:
                'Possível duplicidade com uma compra já cadastrada neste cartão e fatura.',
            selectable: false,
          ),
        );
        continue;
      }
      items.add(
        StatementImportItem(
          id: id,
          description: description,
          date: row.date,
          cents: row.cents,
          kind: 'purchase',
          note: ownTransfer
              ? 'Transferência própria: principal fora dos gastos; juros e IOF continuam nas despesas. Valor integral mantido na fatura.'
              : 'Compra avulsa nesta fatura. Confira se a parcela já foi registrada.',
          selectable: true,
          record: {
            'id': id,
            'cardId': cardId,
            'date': row.date,
            'description': description,
            'category': categorize(description) ?? 'Outros',
            'amount': row.cents.abs(),
            'count': 1,
            'firstMonth': billMonth,
            'statementImportId': id,
            if (row.financedTransfer) 'financedTransfer': true,
            if (row.transferPrincipal != null)
              'transferPrincipal': row.transferPrincipal,
            if (row.ownTransfer) 'ownTransfer': true,
            if (row.accountKey != null) 'statementAccountKey': row.accountKey,
          },
        ),
      );
      continue;
    }

    final kind = row.cents > 0 ? 'income' : 'expense';
    final investment = classifyInvestmentEntry({
      'description': description,
      'kind': kind,
    });
    final isInvestment = isInvestmentEntry(investment);
    final cardPayment = _looksLikeCardPayment(description);
    if (cardPayment ||
        (!isInvestment &&
            (ownTransfer || _looksLikeOwnTransfer(description)))) {
      items.add(
        StatementImportItem(
          id: id,
          description: description,
          date: row.date,
          cents: row.cents,
          kind: 'review',
          note: cardPayment
              ? 'Pagamento de fatura: registre em Gastos → Cartão para evitar duplicidade.'
              : 'Possível transferência própria. Confira antes de tratá-la como receita ou despesa.',
          selectable: false,
        ),
      );
      continue;
    }

    final sameFinancialRows = oldEntries.where((entry) {
      if (entry['date'] != row.date ||
          entry['kind'] != kind ||
          entry['amount'] != row.cents.abs() ||
          _normalize(entry['description']) != normalized) {
        return false;
      }
      final existingAccountKey = entry['statementAccountKey'];
      if (row.accountKey != null && existingAccountKey != null) {
        return existingAccountKey == row.accountKey;
      }
      return true;
    }).toList();
    final sameScopedRows = row.accountKey == null
        ? sameFinancialRows
        : sameFinancialRows
              .where((entry) => entry['statementAccountKey'] == row.accountKey)
              .toList();
    final accountAmbiguous =
        row.accountKey != null &&
        sameFinancialRows.any((entry) => entry['statementAccountKey'] == null);
    final priorImportCount = oldEntries
        .where((entry) => entry['statementImportId'] == id)
        .length;
    final duplicate = priorImportCount > 0 || ordinal < sameScopedRows.length;
    if (duplicate) {
      items.add(
        StatementImportItem(
          id: id,
          description: description,
          date: row.date,
          cents: row.cents,
          kind: 'duplicate',
          note:
              'Mesmo tipo, descrição, data e valor de um lançamento existente; revise antes de importar.',
          selectable: false,
        ),
      );
      continue;
    }

    // A manual row has no account identity, so a matching manual transaction
    // is shown as a review instead of being silently skipped or duplicated.
    items.add(
      StatementImportItem(
        id: id,
        description: description,
        date: row.date,
        cents: row.cents,
        kind: accountAmbiguous ? 'review' : kind,
        note: accountAmbiguous
            ? 'Há lançamento manual igual sem conta identificada. Confira se é desta conta antes de importar.'
            : isInvestment
            ? '${investmentGroupOf(investment) == 'reserve' ? 'Reserva de emergência' : 'Movimento fora do orçamento mensal'}. Não compõe receitas ou despesas de consumo.${row.accountKey == null ? ' $sourceFormat sem conta identificada; confirme possíveis duplicidades de outros extratos.' : ''}'
            : row.accountKey == null
            ? '$sourceFormat sem conta identificada; confirme possíveis duplicidades de outros extratos.'
            : 'Lançamento liquidado importado do extrato.',
        selectable: !accountAmbiguous,
        record: accountAmbiguous
            ? null
            : classifyInvestmentEntry({
                'id': id,
                'kind': kind,
                'date': row.date,
                'description': description,
                'amount': row.cents.abs(),
                'type': 'Extrato',
                'method': 'Conta bancária',
                'party': kind == 'income' ? description : '',
                'category': kind == 'expense'
                    ? categorize(description) ?? 'Outros'
                    : '',
                'status': 'settled',
                'recurring': false,
                'overrides': null,
                'statementImportId': id,
                if (row.accountKey != null)
                  'statementAccountKey': row.accountKey,
              }),
      ),
    );
  }

  return StatementImportPlan(
    items: List.unmodifiable(items),
    outsidePeriod: outsidePeriod,
    source: Map<String, dynamic>.from(ledger),
  );
}

void _validatePeriod(String from, String to) {
  if (!_validDate(from) || !_validDate(to) || from.compareTo(to) > 0) {
    throw const FormatException(
      'Informe um período válido de AAAA-MM-DD, com início anterior ao fim.',
    );
  }
}

void _validateRow(StatementRow row) {
  if (!_validDate(row.date)) {
    throw const FormatException('O extrato contém uma data inválida.');
  }
  if (row.description.trim().isEmpty || row.description.length > 500) {
    throw const FormatException('O extrato contém uma descrição inválida.');
  }
  if (row.externalId != null && row.externalId!.length > 500) {
    throw const FormatException('O extrato contém um identificador inválido.');
  }
  if (row.accountKey != null && row.accountKey!.length > 200) {
    throw const FormatException('O extrato contém uma conta inválida.');
  }
}

bool _validDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final parsed = DateTime.tryParse(value);
  return parsed != null &&
      '${parsed.year.toString().padLeft(4, '0')}-'
              '${parsed.month.toString().padLeft(2, '0')}-'
              '${parsed.day.toString().padLeft(2, '0')}' ==
          value;
}

bool _validMonth(String? value) =>
    value != null && RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(value);

List<Map<String, dynamic>> _records(Object? value) => value is List
    ? value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
    : <Map<String, dynamic>>[];

String _normalize(Object? text) => (text ?? '')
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

bool _looksLikeCardPayment(String description) {
  final text = _normalize(description);
  if (RegExp(
    r'^pagamento em \d{1,2} (jan|fev|mar|abr|mai|jun|jul|ago|set|out|nov|dez)\b',
  ).hasMatch(text)) {
    return true;
  }
  return RegExp(
    r'\b(pagamento|pagto|pgto|liquidacao|liquidar)\b.*\b(fatura|cartao|cartao de credito)\b|\b(fatura|cartao de credito)\b.*\b(pagamento|pagto|pgto)\b',
  ).hasMatch(text);
}

bool _looksLikeOwnTransfer(String description) {
  final text = _normalize(description);
  return RegExp(
    r'\b(transferencia entre contas|transferencia propria|mesma titularidade|conta propria|aplicacao|resgate de aplicacao)\b',
  ).hasMatch(text);
}

String _stableId(String prefix, Iterable<String> parts) {
  // A digest is deterministic across runs and keeps account identifiers and
  // transaction descriptions out of user-visible ledger IDs.
  final input = jsonEncode([prefix, ...parts]);
  return 'stmt-$prefix-${sha256.convert(utf8.encode(input))}';
}

void _validateLedgerCollections(Map<String, dynamic> ledger) {
  const keys = ['cards', 'entries', 'purchases', 'payments'];
  final allIds = <String>{};
  for (final key in keys) {
    final value = ledger[key];
    if (value is! List || value.any((item) => item is! Map)) {
      throw FormatException('A lista "$key" está ausente ou inválida.');
    }
    for (final item in value.cast<Map>()) {
      final id = item['id'];
      if (id is! String || id.trim().isEmpty || !allIds.add(id)) {
        throw FormatException(
          'Há um identificador ausente ou repetido em "$key".',
        );
      }
    }
  }
}
