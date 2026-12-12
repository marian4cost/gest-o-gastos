import 'finance.dart';

String normalizeCategoryName(String value) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüç';
  const to = 'aaaaaeeeeiiiiooooouuuuc';
  var result = value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  for (var i = 0; i < from.length; i++) {
    result = result.replaceAll(from[i], to[i]);
  }
  return result.replaceAll(RegExp(r'[\u0300-\u036f]'), '');
}

String categoryBucket(Object? value) {
  final name = (value ?? '').toString().trim();
  return name.isEmpty || normalizeCategoryName(name) == 'outros'
      ? 'Sem categoria'
      : name;
}

class CategoryExpense {
  const CategoryExpense({
    required this.key,
    required this.collection,
    required this.index,
    required this.description,
    required this.category,
    required this.amount,
    required this.recurring,
    this.installment,
  });
  final String key;
  final String collection;
  final int index;
  final String description;
  final String category;
  final int amount;
  final bool recurring;
  final String? installment;
}

List<CategoryExpense> categoryExpenses(
  Map<String, dynamic> ledger,
  String month,
) {
  final result = <CategoryExpense>[];
  final entries = ledger['entries'] as List? ?? [];
  for (var index = 0; index < entries.length; index++) {
    if (entries[index] is! Map) continue;
    final source = Map<String, dynamic>.from(entries[index] as Map);
    final occurrence = movements({
      'entries': [source],
    }, month);
    for (final entry in occurrence) {
      if (entry['kind'] != 'expense' ||
          isInvestmentEntry(entry) ||
          isOwnTransfer(entry, names: ownTransferNames(ledger))) {
        continue;
      }
      result.add(
        CategoryExpense(
          key: 'entries:$index',
          collection: 'entries',
          index: index,
          description: (entry['description'] ?? 'Despesa').toString(),
          category: categoryBucket(entry['category']),
          amount: (entry['amount'] as num? ?? 0).toInt(),
          recurring: source['recurring'] == true,
        ),
      );
    }
  }
  final purchases = ledger['purchases'] as List? ?? [];
  for (var index = 0; index < purchases.length; index++) {
    if (purchases[index] is! Map) continue;
    final purchase = Map<String, dynamic>.from(purchases[index] as Map);
    if (isInvestmentEntry(purchase)) continue;
    final bills = statements({
      ...ledger,
      'purchases': [purchase],
      'payments': [],
    });
    for (final item
        in bills.where((b) => b.month == month).expand((b) => b.items)) {
      final consumed = consumptionAmount(
        purchase,
        item.amount,
        names: ownTransferNames(ledger),
        installmentNumber: item.number,
      );
      if (consumed == 0) continue;
      result.add(
        CategoryExpense(
          key: 'purchases:$index',
          collection: 'purchases',
          index: index,
          description: (purchase['description'] ?? 'Compra').toString(),
          category: categoryBucket(purchase['category']),
          amount: consumed,
          recurring: false,
          installment: '${item.number}/${purchase['count'] ?? 1}',
        ),
      );
    }
  }
  return result;
}

List<String> categoryNames(Map<String, dynamic> ledger) {
  final names = <String>[
    'Alimentação',
    'Transporte',
    'Moradia',
    'Saúde',
    'Educação',
    'Lazer',
  ];
  for (final item in ledger['categories'] as List? ?? []) {
    final value = item is Map ? item['name'] : item;
    if (value is String && value.trim().isNotEmpty) names.add(value.trim());
  }
  for (final collection in ['entries', 'purchases']) {
    for (final item in (ledger[collection] as List? ?? []).whereType<Map>()) {
      names.add(categoryBucket(item['category']));
      for (final override
          in (item['overrides'] is Map
              ? (item['overrides'] as Map).values
              : const <dynamic>[])) {
        if (override is Map && override.containsKey('category')) {
          names.add(categoryBucket(override['category']));
        }
      }
    }
  }
  final unique = <String, String>{};
  for (final name in names) {
    if (categoryBucket(name) != 'Sem categoria') {
      unique.putIfAbsent(normalizeCategoryName(name), () => name);
    }
  }
  return unique.values.toList()..sort();
}

Map<String, dynamic> _copyLedger(Map<String, dynamic> ledger) => {
  ...ledger,
  for (final key in ['entries', 'purchases', 'categories'])
    key: (ledger[key] as List? ?? [])
        .map((item) => item is Map ? Map<String, dynamic>.from(item) : item)
        .toList(),
};

Map<String, dynamic> createCategory(Map<String, dynamic> ledger, String name) {
  final trimmed = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  final normalized = normalizeCategoryName(trimmed);
  if (normalized.isEmpty) throw ArgumentError('Digite o nome da categoria.');
  if (['outros', 'sem categoria'].contains(normalized)) {
    throw ArgumentError(
      'Escolha outro nome; este identifica itens não categorizados.',
    );
  }
  if (categoryNames(
    ledger,
  ).any((n) => normalizeCategoryName(n) == normalized)) {
    throw ArgumentError('Esta categoria já existe.');
  }
  final updated = _copyLedger(ledger);
  (updated['categories'] as List).add({
    'id': 'category-$normalized',
    'name': trimmed,
  });
  return updated;
}

Map<String, dynamic> assignCategory(
  Map<String, dynamic> ledger,
  String month,
  Iterable<CategoryExpense> selected,
  String category,
) {
  final name = categoryNames(ledger)
      .where((n) => normalizeCategoryName(n) == normalizeCategoryName(category))
      .firstOrNull;
  if (name == null) throw ArgumentError('Escolha uma categoria existente.');
  final updated = _copyLedger(ledger);
  for (final item in selected) {
    final source =
        (updated[item.collection] as List)[item.index] as Map<String, dynamic>;
    if (item.recurring) {
      final overrides = Map<String, dynamic>.from(
        source['overrides'] as Map? ?? {},
      );
      overrides[month] = {
        ...Map<String, dynamic>.from(overrides[month] as Map? ?? {}),
        'category': name,
      };
      source['overrides'] = overrides;
    } else {
      source['category'] = name;
    }
  }
  return updated;
}
