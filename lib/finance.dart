import 'dart:math' as math;

import 'investment_movements.dart';
import 'own_transfers.dart';

export 'investment_movements.dart';
export 'own_transfers.dart';

String _dateString(Object? date) {
  if (date is DateTime) {
    final local = date;
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
  return (date ?? '').toString().substring(
    0,
    math.min((date ?? '').toString().length, 10),
  );
}

String monthOf(Object? date) =>
    _dateString(date).substring(0, math.min(_dateString(date).length, 7));

String shiftMonth(String month, int amount) {
  final parts = month.substring(0, 7).split('-');
  final shifted = DateTime.utc(
    int.parse(parts[0]),
    int.parse(parts[1]) + amount,
    1,
  );
  return '${shifted.year.toString().padLeft(4, '0')}-'
      '${shifted.month.toString().padLeft(2, '0')}';
}

/// Parses Brazilian or English decimal/grouping formats to integer centavos.
int? parseMoney(Object? input) {
  var value = (input ?? '').toString().trim().replaceFirst(
    RegExp(r'^R\$\s*', caseSensitive: false),
    '',
  );
  if (RegExp(r'^[+-]?\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?$').hasMatch(value)) {
    value = value.replaceAll('.', '');
  } else if (RegExp(r'^[+-]?\d{1,3}(?:,\d{3})+\.\d{1,2}$').hasMatch(value)) {
    value = value.replaceAll(',', '');
  }
  final parsed = RegExp(r'^([+-]?)(\d+)(?:[.,](\d{1,2}))?$').firstMatch(value);
  if (parsed == null) return null;
  final fraction = (parsed.group(3) ?? '').padRight(2, '0');
  final amount =
      int.parse(parsed.group(2)!) * 100 + (int.tryParse(fraction) ?? 0);
  return parsed.group(1) == '-' ? -amount : amount;
}

int _number(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? fallback;
}

String _dayInMonth(String month, Object? day) {
  final parts = month.split('-');
  final year = int.parse(parts[0]);
  final monthNumber = int.parse(parts[1]);
  final lastDay = DateTime.utc(year, monthNumber + 1, 0).day;
  final selectedDay = _number(day, 1).clamp(1, lastDay);
  return '$month-${selectedDay.toString().padLeft(2, '0')}';
}

Map<String, String> statementDates(Map<String, dynamic> card, String month) {
  final dueMonth = month.substring(0, 7);
  final closingDay = _number(card['closingDay']);
  final dueDay = _number(card['dueDay']);
  final closingMonth = closingDay >= dueDay
      ? shiftMonth(dueMonth, -1)
      : dueMonth;
  return {
    'closing': _dayInMonth(closingMonth, closingDay),
    'due': _dayInMonth(dueMonth, dueDay),
  };
}

String firstStatement(Map<String, dynamic> card, Object? date) {
  var month = monthOf(date);
  if (_number(card['closingDay']) >= _number(card['dueDay'])) {
    month = shiftMonth(month, 1);
  }
  if (_dateString(date).compareTo(statementDates(card, month)['closing']!) >=
      0) {
    month = shiftMonth(month, 1);
  }
  return month;
}

class Installment {
  const Installment({
    required this.purchase,
    required this.number,
    required this.amount,
  });

  final Map<String, dynamic> purchase;
  final int number;
  final int amount;
}

class FinanceStatement {
  const FinanceStatement({
    required this.card,
    required this.month,
    required this.closing,
    required this.due,
    required this.items,
    required this.total,
    required this.paid,
    required this.remaining,
  });

  final Map<String, dynamic> card;
  final String month;
  final String closing;
  final String due;
  final List<Installment> items;
  final int total;
  final int paid;
  final int remaining;
}

int _installmentAmount(int total, int count, int number) {
  final quotient = total ~/ count;
  final remainder = total - quotient * count;
  return quotient + (number <= remainder ? 1 : 0);
}

List<FinanceStatement> statements(Map<String, dynamic> state) {
  final cardList = (state['cards'] as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
  final cardsById = {for (final card in cardList) card['id']: card};
  final grouped = <String, _StatementBuilder>{};

  _StatementBuilder getStatement(Map<String, dynamic> card, String month) {
    final key = '${card['id']}:$month';
    return grouped.putIfAbsent(key, () {
      final dates = statementDates(card, month);
      return _StatementBuilder(
        card: card,
        month: month,
        closing: dates['closing']!,
        due: dates['due']!,
      );
    });
  }

  for (final raw in (state['purchases'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final purchase = Map<String, dynamic>.from(raw);
    final card = cardsById[purchase['cardId']];
    if (card == null) continue;
    final count = math.max(1, _number(purchase['count'], 1));
    final total = _number(purchase['amount']);
    if (total < 0) continue;
    final start = purchase['firstMonth']?.toString();
    final firstMonth = start == null || start.isEmpty
        ? firstStatement(card, purchase['date'])
        : start;
    for (var number = 1; number <= count; number += 1) {
      final month = shiftMonth(firstMonth, number - 1);
      final statement = getStatement(card, month);
      final amount = _installmentAmount(total, count, number);
      statement.items.add(
        Installment(purchase: purchase, number: number, amount: amount),
      );
      statement.total += amount;
    }
  }

  for (final raw in (state['payments'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final payment = Map<String, dynamic>.from(raw);
    final card = cardsById[payment['cardId']];
    final month = payment['month']?.toString();
    if (card == null || month == null || month.length < 7) continue;
    getStatement(card, month.substring(0, 7)).paid += _number(
      payment['amount'],
    );
  }

  return grouped.values
      .map(
        (builder) => FinanceStatement(
          card: builder.card,
          month: builder.month,
          closing: builder.closing,
          due: builder.due,
          items: List.unmodifiable(builder.items),
          total: builder.total,
          paid: builder.paid,
          remaining: math.max(0, builder.total - builder.paid),
        ),
      )
      .toList()
    ..sort((a, b) {
      final monthOrder = a.month.compareTo(b.month);
      if (monthOrder != 0) return monthOrder;
      return (a.card['name'] ?? '').toString().compareTo(
        (b.card['name'] ?? '').toString(),
      );
    });
}

class _StatementBuilder {
  _StatementBuilder({
    required this.card,
    required this.month,
    required this.closing,
    required this.due,
  });

  final Map<String, dynamic> card;
  final String month;
  final String closing;
  final String due;
  final List<Installment> items = [];
  int total = 0;
  int paid = 0;
}

List<Map<String, dynamic>> movements(Map<String, dynamic> state, String month) {
  final target = month.substring(0, 7);
  final results = <Map<String, dynamic>>[];
  for (final raw in (state['entries'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final entry = Map<String, dynamic>.from(raw);
    final startMonth = monthOf(entry['date']);
    if (entry['recurring'] == true) {
      if (target.compareTo(startMonth) < 0) continue;
      final originalDate = _dateString(entry['date']);
      final day = originalDate.length >= 10
          ? originalDate.substring(8, 10)
          : '01';
      final overrides = entry['overrides'];
      final override = overrides is Map && overrides[target] is Map
          ? Map<String, dynamic>.from(overrides[target] as Map)
          : <String, dynamic>{};
      results.add({
        ...entry,
        'status': target == startMonth ? entry['status'] : 'pending',
        ...override,
        'id': '${entry['id']}@$target',
        'sourceId': entry['id'],
        'occurrence': target,
        'date': _dayInMonth(target, int.tryParse(day)),
        'occurrenceMonth': target,
      });
    } else if (startMonth == target) {
      results.add({
        ...entry,
        'sourceId': entry['id'],
        'occurrence': target,
        'occurrenceMonth': target,
      });
    }
  }
  return results;
}

class MonthSummary {
  const MonthSummary({
    required this.income,
    required this.expenses,
    required this.cashIn,
    required this.cashOut,
    required this.categories,
  });

  final int income;
  final int expenses;
  final int cashIn;
  final int cashOut;
  final Map<String, int> categories;
}

MonthSummary monthSummary(Map<String, dynamic> state, String month) {
  final direct = movements(state, month)
      .where(
        (entry) =>
            !isInvestmentEntry(entry) &&
            !isOwnTransfer(entry, names: ownTransferNames(state)),
      )
      .toList();
  final invoiceItems = statements(state)
      .where((statement) => statement.month == month)
      .expand((statement) => statement.items)
      .where((item) => !isInvestmentEntry(item.purchase))
      .toList();
  final incomes = direct.where((entry) => entry['kind'] == 'income').toList();
  final directExpenses = direct
      .where((entry) => entry['kind'] == 'expense')
      .toList();
  final income = incomes.fold<int>(
    0,
    (sum, entry) => sum + _number(entry['amount']),
  );
  final expenses =
      directExpenses.fold<int>(
        0,
        (sum, entry) => sum + _number(entry['amount']),
      ) +
      invoiceItems.fold<int>(
        0,
        (sum, item) =>
            sum +
            consumptionAmount(
              item.purchase,
              item.amount,
              names: ownTransferNames(state),
              installmentNumber: item.number,
            ),
      );
  final cashIn = incomes
      .where((entry) => entry['status'] == 'settled')
      .fold<int>(0, (sum, entry) => sum + _number(entry['amount']));
  final cashOut =
      directExpenses
          .where((entry) => entry['status'] == 'settled')
          .fold<int>(0, (sum, entry) => sum + _number(entry['amount'])) +
      (state['payments'] as List? ?? const [])
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .where((payment) => monthOf(payment['date']) == month)
          .fold<int>(0, (sum, payment) => sum + _number(payment['amount']));
  final categories = <String, int>{};
  for (final entry in directExpenses) {
    final category = (entry['category']?.toString().trim().isNotEmpty ?? false)
        ? entry['category'].toString()
        : 'Sem categoria';
    categories[category] =
        (categories[category] ?? 0) + _number(entry['amount']);
  }
  for (final item in invoiceItems) {
    final consumed = consumptionAmount(
      item.purchase,
      item.amount,
      names: ownTransferNames(state),
      installmentNumber: item.number,
    );
    if (consumed == 0) continue;
    final category =
        (item.purchase['category']?.toString().trim().isNotEmpty ?? false)
        ? item.purchase['category'].toString()
        : 'Sem categoria';
    categories[category] = (categories[category] ?? 0) + consumed;
  }
  return MonthSummary(
    income: income,
    expenses: expenses,
    cashIn: cashIn,
    cashOut: cashOut,
    categories: categories,
  );
}

int availableLimit(Map<String, dynamic> state, Object cardOrId) {
  final card = cardOrId is Map
      ? Map<String, dynamic>.from(cardOrId)
      : (state['cards'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .cast<Map<String, dynamic>?>()
            .firstWhere((item) => item?['id'] == cardOrId, orElse: () => null);
  if (card == null) return 0;
  final outstanding = statements(state)
      .where((statement) => statement.card['id'] == card['id'])
      .fold<int>(0, (sum, statement) => sum + statement.remaining);
  return math.max(0, _number(card['limit']) - outstanding);
}

String? categorize(String description, {String? card}) {
  final text = description.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9áéíóúãõâêôç ]'),
    ' ',
  );
  const patterns = <String, List<String>>{
    'Alimentação': [
      'mercado',
      'supermercado',
      'padaria',
      'restaurante',
      'ifood',
      'food',
      'lanchonete',
      'açougue',
      'hortifruti',
    ],
    'Transporte': [
      'uber',
      '99pop',
      'combustivel',
      'posto ',
      'gasolina',
      'estacionamento',
      'metro',
      'ônibus',
      'onibus',
    ],
    'Moradia': [
      'aluguel',
      'condominio',
      'energia',
      'eletricidade',
      'sabesp',
      'internet',
      'agua',
    ],
    'Saúde': [
      'farmacia',
      'drogaria',
      'hospital',
      'clinica',
      'médico',
      'medico',
      'laboratorio',
      'laboratório',
    ],
    'Educação': [
      'faculdade',
      'universidade',
      'escola',
      'livraria',
      'curso',
      'udemy',
    ],
    'Lazer': [
      'cinema',
      'spotify',
      'netflix',
      'prime video',
      'disney+',
      'teatro',
      'show',
    ],
  };
  for (final entry in patterns.entries) {
    if (entry.value.any(text.contains)) return entry.key;
  }
  return null;
}

class FinanceInsight {
  const FinanceInsight({
    required this.kind,
    required this.title,
    required this.detail,
    this.amount,
    this.changePercent,
    this.category,
  });

  final String kind;
  final String title;
  final String detail;
  final int? amount;
  final double? changePercent;
  final String? category;
}

/// Generates evidence-backed monthly analysis without sending financial data
/// outside the device.
List<FinanceInsight> insights(Map<String, dynamic> state, String month) {
  final result = <FinanceInsight>[];
  final current = monthSummary(state, month);
  final previous = monthSummary(state, shiftMonth(month, -1));

  final categories = current.categories.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  for (final entry in categories.take(3)) {
    result.add(
      FinanceInsight(
        kind: 'category',
        title: entry.key,
        detail: 'Maior categoria de despesa neste mês',
        amount: entry.value,
        category: entry.key,
      ),
    );
  }

  if (previous.expenses > 0) {
    final change = (current.expenses - previous.expenses) / previous.expenses;
    result.add(
      FinanceInsight(
        kind: 'monthComparison',
        title: change >= 0 ? 'Despesas aumentaram' : 'Despesas diminuíram',
        detail: 'Comparação com ${shiftMonth(month, -1)}',
        amount: current.expenses - previous.expenses,
        changePercent: change,
      ),
    );
  }

  final future = statements(state)
      .where(
        (statement) =>
            statement.month.compareTo(month) > 0 && statement.remaining > 0,
      )
      .toList();
  final committed = future.fold<int>(
    0,
    (sum, statement) => sum + statement.remaining,
  );
  if (committed > 0) {
    result.add(
      FinanceInsight(
        kind: 'futureCommitment',
        title: 'Parcelas futuras',
        detail: '${future.length} faturas têm valores previstos',
        amount: committed,
      ),
    );
  }

  final candidates = <String, List<Map<String, dynamic>>>{};
  for (final entry
      in (state['entries'] as List? ?? const []).whereType<Map>()) {
    final map = Map<String, dynamic>.from(entry);
    if (isInvestmentEntry(map) ||
        isOwnTransfer(map, names: ownTransferNames(state))) {
      continue;
    }
    final key = _recurrenceKey(map['description'], map['cardId']);
    if (key.isEmpty) continue;
    candidates.putIfAbsent(key, () => []).add(map);
  }
  final recurring = <String, ({int amount, int count})>{};
  for (final group in candidates.entries) {
    final months = group.value.map((item) => monthOf(item['date'])).toSet();
    final explicitlyRecurring = group.value.any(
      (item) => item['recurring'] == true,
    );
    if (months.length < 3 && !explicitlyRecurring) continue;
    final amounts = group.value.map((item) => _number(item['amount'])).toSet();
    if (amounts.length != 1) continue;
    recurring[group.key] = (
      amount: amounts.first,
      count: explicitlyRecurring ? math.max(3, months.length) : months.length,
    );
  }
  for (final entry in recurring.entries) {
    result.add(
      FinanceInsight(
        kind: 'recurringCharge',
        title: entry.key.split('|').first,
        detail:
            'Cobrança mensal prevista ou observada em ${entry.value.count} meses',
        amount: entry.value.amount,
      ),
    );
  }

  return result;
}

String _recurrenceKey(Object? description, Object? cardId) {
  final normalized = (description ?? '')
      .toString()
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ');
  if (normalized.isEmpty) return '';
  return '$normalized|${(cardId ?? '').toString().toLowerCase()}';
}
