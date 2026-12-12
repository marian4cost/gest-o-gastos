import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'finance.dart';
import 'category_management.dart';

const _teal = Color(0xFF75E2C0);
const _violet = Color(0xFFA7A0FF);
const _rose = Color(0xFFF08CAA);
const _chartPalette = <Color>[
  _teal,
  _violet,
  _rose,
  Color(0xFFFFC779),
  Color(0xFF78C8F5),
  Color(0xFFC3A4FF),
];

Color _cardColor(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return Theme.of(context).brightness == Brightness.dark
      ? const Color(0xFF1C2027)
      : colors.surfaceContainerLow;
}

Color _muted(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: .66);

String _money(int cents) {
  final negative = cents < 0;
  final absolute = cents.abs();
  final reais = (absolute ~/ 100).toString();
  final grouped = reais.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return '${negative ? '-' : ''}R\$ $grouped,${(absolute % 100).toString().padLeft(2, '0')}';
}

String _masked(bool hideAmounts) => hideAmounts ? '••••••' : '';

/// Cumulative settled cash movements for the selected calendar month.
class YieldChart extends StatelessWidget {
  const YieldChart({
    super.key,
    required this.ledger,
    required this.month,
    required this.hideAmounts,
  });

  final Map<String, dynamic> ledger;
  final String month;
  final bool hideAmounts;

  @override
  Widget build(BuildContext context) {
    final parsedMonth = month.substring(0, 7);
    final split = parsedMonth.split('-');
    final daysInMonth = DateTime.utc(
      int.parse(split[0]),
      int.parse(split[1]) + 1,
      0,
    ).day;
    final incoming = List<int>.filled(daysInMonth, 0);
    final outgoing = List<int>.filled(daysInMonth, 0);

    for (final entry in movements(ledger, parsedMonth)) {
      if (isInvestmentEntry(entry) ||
          isOwnTransfer(entry, names: ownTransferNames(ledger))) {
        continue;
      }
      if (entry['status'] != 'settled') continue;
      final date = DateTime.tryParse(entry['date']?.toString() ?? '');
      if (date == null || monthOf(date) != parsedMonth) continue;
      final day = date.day - 1;
      final amount = (entry['amount'] as num?)?.toInt() ?? 0;
      if (entry['kind'] == 'income') incoming[day] += amount.abs();
      if (entry['kind'] == 'expense') outgoing[day] += amount.abs();
    }
    for (final raw in (ledger['payments'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final payment = Map<String, dynamic>.from(raw);
      final date = DateTime.tryParse(payment['date']?.toString() ?? '');
      if (date == null || monthOf(date) != parsedMonth) continue;
      outgoing[date.day - 1] += ((payment['amount'] as num?)?.toInt() ?? 0)
          .abs();
    }

    final incomingLine = _cumulative(incoming);
    final outgoingLine = _cumulative(outgoing);
    final hasData = incomingLine.last > 0 || outgoingLine.last > 0;
    final incomingTotal = incomingLine.last;
    final outgoingTotal = outgoingLine.last;
    final colors = Theme.of(context).colorScheme;
    final textColor = colors.onSurface;
    final masked = _masked(hideAmounts);

    return Container(
      decoration: BoxDecoration(
        color: _cardColor(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .28)),
      ),
      padding: const EdgeInsets.all(18),
      child: Semantics(
        container: true,
        label: hideAmounts
            ? 'Evolução do caixa. Entradas e saídas. Valores ocultos.'
            : 'Evolução do caixa. Entradas ${_money(incomingTotal)}. Saídas ${_money(outgoingTotal)}.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Evolução do caixa',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: textColor,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            if (!hasData)
              SizedBox(
                height: 156,
                child: Center(
                  child: Text(
                    'Sem movimentações pagas neste mês',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted(context)),
                  ),
                ),
              )
            else ...[
              SizedBox(
                height: 156,
                width: double.infinity,
                child: CustomPaint(
                  painter: _YieldPainter(
                    incoming: incomingLine,
                    outgoing: outgoingLine,
                    teal: colors.primary,
                    violet: colors.secondary,
                    grid: colors.outlineVariant.withValues(alpha: .35),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 20,
                runSpacing: 8,
                children: [
                  _SeriesLabel(
                    color: colors.primary,
                    title: 'Entradas',
                    value: hideAmounts ? masked : _money(incomingTotal),
                    textColor: textColor,
                  ),
                  _SeriesLabel(
                    color: colors.secondary,
                    title: 'Saídas',
                    value: hideAmounts ? masked : _money(outgoingTotal),
                    textColor: textColor,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<int> _cumulative(List<int> amounts) {
    var total = 0;
    return amounts
        .map((amount) {
          total += amount;
          return total;
        })
        .toList(growable: false);
  }
}

class _SeriesLabel extends StatelessWidget {
  const _SeriesLabel({
    required this.color,
    required this.title,
    required this.value,
    required this.textColor,
  });

  final Color color;
  final String title;
  final String value;
  final Color textColor;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 7),
      Text('$title ', style: TextStyle(color: _muted(context), fontSize: 12)),
      Text(
        value,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class _YieldPainter extends CustomPainter {
  const _YieldPainter({
    required this.incoming,
    required this.outgoing,
    required this.teal,
    required this.violet,
    required this.grid,
  });

  final List<int> incoming;
  final List<int> outgoing;
  final Color teal;
  final Color violet;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 8.0;
    const right = 8.0;
    const top = 8.0;
    const bottom = 18.0;
    final chart = Rect.fromLTRB(
      left,
      top,
      size.width - right,
      size.height - bottom,
    );
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var row = 0; row < 4; row++) {
      final y = chart.top + chart.height * row / 3;
      canvas.drawLine(Offset(chart.left, y), Offset(chart.right, y), gridPaint);
    }
    final maximum = math.max(
      1,
      math.max(incoming.isEmpty ? 0 : incoming.last, outgoing.last),
    );
    Path makePath(List<int> values) {
      final points = <Offset>[];
      for (var i = 0; i < values.length; i++) {
        final x = chart.left + chart.width * i / math.max(1, values.length - 1);
        final y = chart.bottom - chart.height * values[i] / maximum;
        points.add(Offset(x, y));
      }
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        final previous = points[i - 1];
        final current = points[i];
        final middleX = (previous.dx + current.dx) / 2;
        path.cubicTo(
          middleX,
          previous.dy,
          middleX,
          current.dy,
          current.dx,
          current.dy,
        );
      }
      return path;
    }

    void drawSeries(List<int> values, Color color) {
      final path = makePath(values);
      final fillPath = Path.from(path)
        ..lineTo(chart.right, chart.bottom)
        ..lineTo(chart.left, chart.bottom)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: .2), color.withValues(alpha: 0)],
          ).createShader(chart),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    drawSeries(outgoing, violet);
    drawSeries(incoming, teal);
  }

  @override
  bool shouldRepaint(covariant _YieldPainter oldDelegate) =>
      oldDelegate.incoming != incoming ||
      oldDelegate.outgoing != outgoing ||
      oldDelegate.teal != teal ||
      oldDelegate.violet != violet ||
      oldDelegate.grid != grid;
}

/// Category share donut, with the sixth segment grouping all remaining spend.
class CategoryDonut extends StatelessWidget {
  const CategoryDonut({
    super.key,
    required this.categories,
    required this.hideAmounts,
  });

  final Map<String, int> categories;
  final bool hideAmounts;

  @override
  Widget build(BuildContext context) {
    final grouped = <String, int>{};
    for (final entry in categories.entries) {
      final key = categoryBucket(entry.key);
      grouped[key] = (grouped[key] ?? 0) + entry.value;
    }
    final sorted = grouped.entries.where((entry) => entry.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final visible = sorted.take(5).toList();
    final remainder = sorted
        .skip(5)
        .fold<int>(0, (sum, item) => sum + item.value);
    final rows = <_CategorySlice>[
      for (var i = 0; i < visible.length; i++)
        _CategorySlice(visible[i].key, visible[i].value, _chartPalette[i]),
      if (remainder > 0)
        _CategorySlice('Outras categorias', remainder, _chartPalette[5]),
    ];
    final total = rows.fold<int>(0, (sum, item) => sum + item.amount);
    final colors = Theme.of(context).colorScheme;
    final label = hideAmounts
        ? 'Gastos por categoria. Valores ocultos.'
        : 'Gastos por categoria. Total ${_money(total)}.';

    return Container(
      decoration: BoxDecoration(
        color: _cardColor(context),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: .28)),
      ),
      padding: const EdgeInsets.all(18),
      child: Semantics(
        container: true,
        label: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gastos por categoria',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 18),
            if (total <= 0)
              SizedBox(
                height: 150,
                child: Center(
                  child: Text(
                    'Sem gastos categorizados neste período',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted(context)),
                  ),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 370;
                  final donut = SizedBox(
                    width: compact ? 148 : 156,
                    height: 156,
                    child: CustomPaint(
                      painter: _DonutPainter(
                        slices: rows,
                        total: total,
                        track: colors.surfaceContainerHighest,
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Total',
                              style: TextStyle(
                                color: _muted(context),
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              width: 100,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  hideAmounts ? '••••' : _money(total),
                                  style: TextStyle(
                                    color: colors.onSurface,
                                    fontSize: hideAmounts ? 17 : 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  final legend = Column(
                    children: [
                      for (final slice in rows)
                        _CategoryLegend(
                          slice: slice,
                          total: total,
                          hideAmounts: hideAmounts,
                        ),
                    ],
                  );
                  if (compact) {
                    return Column(
                      children: [donut, const SizedBox(height: 16), legend],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      donut,
                      const SizedBox(width: 16),
                      Expanded(child: legend),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _CategorySlice {
  const _CategorySlice(this.name, this.amount, this.color);

  final String name;
  final int amount;
  final Color color;
}

class _CategoryLegend extends StatelessWidget {
  const _CategoryLegend({
    required this.slice,
    required this.total,
    required this.hideAmounts,
  });

  final _CategorySlice slice;
  final int total;
  final bool hideAmounts;

  @override
  Widget build(BuildContext context) {
    final percent = slice.amount * 100 / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: slice.color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              slice.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            hideAmounts ? '••••' : '${percent.toStringAsFixed(0)}%',
            style: TextStyle(color: _muted(context), fontSize: 11),
          ),
          const SizedBox(width: 6),
          Text(
            hideAmounts ? '••••' : _money(slice.amount),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.slices,
    required this.total,
    required this.track,
  });

  final List<_CategorySlice> slices;
  final int total;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const stroke = 19.0;
    final radius = math.min(size.width, size.height) / 2 - stroke / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    var start = -math.pi / 2;
    for (final slice in slices) {
      final sweep = math.pi * 2 * slice.amount / total;
      canvas.drawArc(
        rect,
        start,
        math.max(0, sweep - .035),
        false,
        Paint()
          ..color = slice.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.slices != slices ||
      oldDelegate.total != total ||
      oldDelegate.track != track;
}
