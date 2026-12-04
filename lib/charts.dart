import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'finance.dart';

/// Shows monthly income and expense totals for the six months ending at [month].
class IncomeExpenseChart extends StatelessWidget {
  const IncomeExpenseChart({
    super.key,
    required this.state,
    required this.month,
    this.onMonthSelected,
  });

  final Map<String, dynamic> state;
  final String month;
  final ValueChanged<String>? onMonthSelected;

  static final _currency = NumberFormat.currency(
    locale: 'pt_BR',
    symbol: 'R\$',
  );
  static final _monthFormat = DateFormat('MMM', 'pt_BR');

  @override
  Widget build(BuildContext context) {
    final data = List.generate(6, (index) {
      final key = shiftMonth(month, index - 5);
      return (month: key, summary: monthSummary(state, key));
    });
    final maximum = data.fold<int>(
      0,
      (value, item) =>
          math.max(value, math.max(item.summary.income, item.summary.expenses)),
    );
    final colors = Theme.of(context).colorScheme;
    final incomeColor = colors.primary;
    final expenseColor = colors.error;
    final hasValues = maximum > 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ganhos e despesas',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Últimos 6 meses',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _Legend(color: incomeColor, label: 'Ganhos'),
                _Legend(color: expenseColor, label: 'Despesas'),
              ],
            ),
            const SizedBox(height: 14),
            if (hasValues)
              SizedBox(
                height: 174,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in data)
                      Expanded(
                        child: _MonthBars(
                          month: item.month,
                          income: item.summary.income,
                          expenses: item.summary.expenses,
                          maximum: maximum,
                          selected: item.month == month,
                          incomeColor: incomeColor,
                          expenseColor: expenseColor,
                          onTap: onMonthSelected == null
                              ? null
                              : () => onMonthSelected!(item.month),
                        ),
                      ),
                  ],
                ),
              )
            else
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: Text('Sem lançamentos neste período.')),
              ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 7),
      Text(label, style: Theme.of(context).textTheme.labelMedium),
    ],
  );
}

class _MonthBars extends StatelessWidget {
  const _MonthBars({
    required this.month,
    required this.income,
    required this.expenses,
    required this.maximum,
    required this.selected,
    required this.incomeColor,
    required this.expenseColor,
    required this.onTap,
  });

  final String month;
  final int income;
  final int expenses;
  final int maximum;
  final bool selected;
  final Color incomeColor;
  final Color expenseColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final date = DateTime.parse('$month-01');
    final label = DateFormat('MMMM yyyy', 'pt_BR').format(date);
    final shortLabel = IncomeExpenseChart._monthFormat.format(date);
    return Semantics(
      button: onTap != null,
      selected: selected,
      label:
          '$label. Ganhos ${IncomeExpenseChart._currency.format(income / 100)}. '
          'Despesas ${IncomeExpenseChart._currency.format(expenses / 100)}.',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.08)
                : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _Bar(
                        amount: income,
                        maximum: maximum,
                        color: incomeColor,
                      ),
                      const SizedBox(width: 3),
                      _Bar(
                        amount: expenses,
                        maximum: maximum,
                        color: expenseColor,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  shortLabel,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.amount,
    required this.maximum,
    required this.color,
  });

  final int amount;
  final int maximum;
  final Color color;

  @override
  Widget build(BuildContext context) {
    const availableHeight = 136.0;
    final height = amount == 0
        ? 2.0
        : math.max(4.0, availableHeight * amount / maximum);
    return Flexible(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          width: 11,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ),
      ),
    );
  }
}
