import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'design_system.dart';
import 'finance.dart';
import 'finance_visuals.dart';

String dashboardMoney(int cents, bool hidden) => hidden
    ? 'R\$ ••••'
    : NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(cents / 100);

class HomeDashboard extends StatelessWidget {
  const HomeDashboard({
    super.key,
    required this.ledger,
    required this.month,
    required this.name,
    required this.hideAmounts,
    required this.onCards,
    required this.onStatements,
    required this.onCash,
    this.onCategories,
  });
  final Map<String, dynamic> ledger;
  final String month;
  final String name;
  final bool hideAmounts;
  final VoidCallback onCards;
  final VoidCallback onStatements;
  final VoidCallback onCash;
  final VoidCallback? onCategories;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final summary = monthSummary(ledger, month);
    final bills = statements(ledger).where((b) => b.month == month).toList();
    final total = bills.fold<int>(0, (sum, bill) => sum + bill.total);
    final remaining = bills.fold<int>(0, (sum, bill) => sum + bill.remaining);
    final greeting = switch (DateTime.now().hour) {
      < 12 => 'Bom dia',
      < 18 => 'Boa tarde',
      _ => 'Boa noite',
    };
    final firstName = name.trim().split(RegExp(r'\s+')).first;
    String money(int value) => dashboardMoney(value, hideAmounts);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 150),
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              colors: [Color(0xff214a49), Color(0xff34344f), Color(0xff262b39)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const NeoIcon(NeoSymbol.chart, color: neoMint, size: 28),
                  Text(
                    DateFormat(
                      'MMMM',
                      'pt_BR',
                    ).format(DateTime.parse('$month-01')).toUpperCase(),
                    style: const TextStyle(
                      color: Color(0xffd0e4e1),
                      letterSpacing: 2,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Text(
                '$greeting, $firstName',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.8,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        InkWell(
          onTap: onCards,
          borderRadius: BorderRadius.circular(26),
          child: NeoSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    NeoIcon(NeoSymbol.card, color: colors.secondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Total em faturas',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const NeoIcon(NeoSymbol.arrowRight, size: 18),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  money(total),
                  style: Theme.of(context).textTheme.headlineLarge,
                ),
                const SizedBox(height: 5),
                Text(
                  '${bills.length} fatura(s) no mês · ${money(remaining)} a pagar',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        NeoSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  NeoIcon(NeoSymbol.activity, color: colors.primary),
                  const SizedBox(width: 10),
                  Text(
                    'Fluxo de caixa',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: _Metric(
                      'Entradas recebidas',
                      money(summary.cashIn),
                      colors.primary,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _Metric(
                      'Saídas pagas',
                      money(summary.cashOut),
                      colors.error,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Divider(color: colors.outlineVariant.withValues(alpha: .4)),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Flexible(child: Text('Movimento líquido')),
                  const SizedBox(width: 12),
                  Text(
                    money(summary.cashIn - summary.cashOut),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        NeoSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  NeoIcon(NeoSymbol.wallet, color: colors.secondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Cartão de crédito',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    onPressed: onCards,
                    tooltip: 'Ver cartões',
                    icon: const NeoIcon(NeoSymbol.arrowRight, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                money(total),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                bills
                        .expand((bill) => bill.items)
                        .any(
                          (item) => isOwnTransfer(
                            item.purchase,
                            names: ownTransferNames(ledger),
                          ),
                        )
                    ? 'Inclui transferências no crédito. O principal próprio fica fora dos gastos; a dívida continua na fatura.'
                    : 'Compras e parcelas com vencimento neste mês',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        YieldChart(ledger: ledger, month: month, hideAmounts: hideAmounts),
        const SizedBox(height: 18),
        Semantics(
          button: true,
          label: 'Organizar gastos por categoria',
          child: InkWell(
            onTap: onCategories,
            borderRadius: BorderRadius.circular(24),
            child: Column(
              children: [
                CategoryDonut(
                  categories: summary.categories,
                  hideAmounts: hideAmounts,
                ),
                const SizedBox(height: 6),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text('Organizar categorias'),
                    SizedBox(width: 8),
                    NeoIcon(NeoSymbol.arrowRight, size: 18),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onStatements,
                icon: const NeoIcon(NeoSymbol.download, size: 19),
                label: const Text('Importar extrato'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onCash,
                icon: const NeoIcon(NeoSymbol.add, size: 18),
                label: const Text('Dinheiro físico'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.amount, this.color);
  final String label;
  final String amount;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          amount,
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    ],
  );
}

class ActivityFeed extends StatelessWidget {
  const ActivityFeed({
    super.key,
    required this.ledger,
    required this.month,
    required this.hideAmounts,
    required this.onEntry,
    required this.onPurchase,
    required this.onPayment,
  });
  final Map<String, dynamic> ledger;
  final String? month;
  final bool hideAmounts;
  final ValueChanged<Map<String, dynamic>> onEntry;
  final ValueChanged<Map<String, dynamic>> onPurchase;
  final void Function(Map<String, dynamic>, FinanceStatement) onPayment;
  @override
  Widget build(BuildContext context) => _ActivityBody(
    ledger: ledger,
    month: month,
    hideAmounts: hideAmounts,
    onEntry: onEntry,
    onPurchase: onPurchase,
    onPayment: onPayment,
  );
}

class _ActivityBody extends StatefulWidget {
  const _ActivityBody({
    required this.ledger,
    required this.month,
    required this.hideAmounts,
    required this.onEntry,
    required this.onPurchase,
    required this.onPayment,
  });
  final Map<String, dynamic> ledger;
  final String? month;
  final bool hideAmounts;
  final ValueChanged<Map<String, dynamic>> onEntry;
  final ValueChanged<Map<String, dynamic>> onPurchase;
  final void Function(Map<String, dynamic>, FinanceStatement) onPayment;
  @override
  State<_ActivityBody> createState() => _ActivityBodyState();
}

class _ActivityBodyState extends State<_ActivityBody> {
  String _query = '';
  String _filter = 'Todos';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final month = widget.month;
    final all =
        <
          ({
            String date,
            String description,
            String kind,
            String category,
            int amount,
            VoidCallback open,
          })
        >[];
    final ledger = widget.ledger;
    final entries = (ledger['entries'] as List).cast<Map<String, dynamic>>();
    final visibleEntries = month != null
        ? movements(ledger, month)
        : <Map<String, dynamic>>[
            for (final entry in entries) {...entry, 'sourceId': entry['id']},
            for (final entry in entries)
              if (entry['recurring'] == true && entry['overrides'] is Map)
                for (final key
                    in (entry['overrides'] as Map).keys.whereType<String>())
                  if (key != monthOf(entry['date']) &&
                      RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(key))
                    ...movements({
                      'entries': [entry],
                    }, key),
          ];
    for (final e in visibleEntries) {
      all.add((
        date: e['date'] as String,
        description: e['description'] as String,
        kind: e['kind'] == 'income' ? 'Entradas' : 'Saídas',
        category: isOwnTransfer(e, names: ownTransferNames(ledger))
            ? 'Transferência própria · fora de ganhos/gastos'
            : (e['category']?.toString().isNotEmpty ?? false)
            ? e['category'].toString()
            : (e['method'] ?? '').toString(),
        amount: e['amount'] as int,
        open: () =>
            widget.onEntry(entries.firstWhere((x) => x['id'] == e['sourceId'])),
      ));
    }
    final bills = statements(ledger);
    for (final e in (ledger['payments'] as List).cast<Map<String, dynamic>>()) {
      if (month != null && monthOf(e['date']) != month) continue;
      final bill = bills
          .where((b) => b.card['id'] == e['cardId'] && b.month == e['month'])
          .firstOrNull;
      if (bill == null) continue;
      all.add((
        date: e['date'] as String,
        description: 'Pagamento de fatura',
        kind: 'Pagamentos',
        category: bill.card['name'] as String,
        amount: e['amount'] as int,
        open: () => widget.onPayment(e, bill),
      ));
    }
    for (final e
        in (ledger['purchases'] as List).cast<Map<String, dynamic>>()) {
      if (month != null && monthOf(e['date']) != month) continue;
      final card = (ledger['cards'] as List)
          .cast<Map<String, dynamic>>()
          .where((c) => c['id'] == e['cardId'])
          .firstOrNull;
      all.add((
        date: e['date'] as String,
        description: e['description'] as String,
        kind: 'Cartão',
        category:
            '${card?['name'] ?? 'Cartão'} · ${e['count']} parcela(s)${isOwnTransfer(e, names: ownTransferNames(ledger)) ? ' · Transferência própria: principal fora dos gastos' : ''}',
        amount: e['amount'] as int,
        open: () => widget.onPurchase(e),
      ));
    }
    final selected =
        all
            .where(
              (e) =>
                  (_filter == 'Todos' || e.kind == _filter) &&
                  '${e.description} ${e.category}'.toLowerCase().contains(
                    _query.toLowerCase(),
                  ),
            )
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
    String? last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          onChanged: (v) => setState(() => _query = v),
          decoration: const InputDecoration(
            hintText: 'Buscar atividade',
            prefixIcon: Padding(
              padding: EdgeInsets.all(14),
              child: NeoIcon(NeoSymbol.search, size: 20),
            ),
          ),
        ),
        const SizedBox(height: 14),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final label in [
                'Todos',
                'Entradas',
                'Saídas',
                'Pagamentos',
                'Cartão',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    showCheckmark: false,
                    selected: _filter == label,
                    onSelected: (_) => setState(() => _filter = label),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (selected.isEmpty)
          const Padding(
            padding: EdgeInsets.all(28),
            child: Text(
              'Nenhuma atividade para este filtro.',
              textAlign: TextAlign.center,
            ),
          ),
        for (final item in selected) ...[
          if (last != item.date)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 10),
              child: Text(
                DateFormat(
                  "EEEE, d 'de' MMMM",
                  'pt_BR',
                ).format(DateTime.parse(last = item.date)),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(vertical: 6),
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Center(
                child: NeoIcon(
                  item.kind == 'Entradas'
                      ? NeoSymbol.download
                      : item.kind == 'Cartão'
                      ? NeoSymbol.card
                      : NeoSymbol.upload,
                  size: 20,
                  color: item.kind == 'Entradas'
                      ? colors.primary
                      : colors.secondary,
                ),
              ),
            ),
            title: Text(
              item.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              item.category,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              '${item.kind == 'Entradas' ? '+' : '−'}${dashboardMoney(item.amount, widget.hideAmounts)}',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: item.kind == 'Entradas' ? colors.primary : colors.error,
              ),
            ),
            onTap: item.open,
          ),
        ],
      ],
    );
  }
}
