import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'design_system.dart';
import 'finance.dart' show movements;
import 'investment_movements.dart';

String _money(int? value, bool hidden) => hidden
    ? r'R$ ••••'
    : NumberFormat.currency(
        locale: 'pt_BR',
        symbol: r'R$',
      ).format((value ?? 0) / 100);
String _date(String value) => value.length == 10
    ? '${value.substring(8, 10)}/${value.substring(5, 7)}/${value.substring(0, 4)}'
    : value;

/// Small monthly reserve view. Portfolio positions and brokerage are not part
/// of the monthly spending manager. Legacy ledger fields remain compatible.
class EmergencyReservePage extends StatelessWidget {
  const EmergencyReservePage({
    super.key,
    required this.ledger,
    required this.hideAmounts,
    required this.referenceMonth,
    this.onAddMovement,
    this.onEditMovement,
  });

  final Map<String, dynamic> ledger;
  final bool hideAmounts;
  final String referenceMonth;
  final VoidCallback? onAddMovement;
  final void Function(Map<String, dynamic>)? onEditMovement;

  @override
  Widget build(BuildContext context) => _reserveView(context);
  String get _movementMonth => referenceMonth;

  List<Map<String, dynamic>> _movements(String group, {bool history = false}) {
    final result = <Map<String, dynamic>>[];
    for (final entry
        in (ledger['entries'] as List? ?? const [])
            .cast<Map<String, dynamic>>()) {
      final months = <String>{_movementMonth};
      if (history) {
        // Later recurring occurrences default to pending. Only the source month
        // and explicitly overridden months can affect the effective balance.
        // Visiting these sparse months preserves the entire history without an
        // unbounded loop from the oldest source date to the selected month.
        final date = '${entry['date']}';
        if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
          months.add(date.substring(0, 7));
        }
        if (entry['recurring'] == true && entry['overrides'] is Map) {
          for (final month in (entry['overrides'] as Map).keys) {
            if (month is String &&
                RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month)) {
              months.add(month);
            }
          }
        }
      }
      for (final month in months) {
        if (month.compareTo(_movementMonth) > 0) continue;
        result.addAll(
          movements({
                'entries': [entry],
              }, month)
              .where((e) => investmentGroupOf(e) == group)
              .where((e) => !history || e['status'] == 'settled')
              .map(classifyInvestmentEntry),
        );
      }
    }
    return result;
  }

  Widget _movementList(BuildContext context, String group) {
    final entries = _movements(group)
      ..sort((a, b) => '${b['date']}'.compareTo('${a['date']}'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Movimentos registrados',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (onAddMovement != null)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: onAddMovement,
              icon: const NeoIcon(NeoSymbol.add),
              label: const Text('Adicionar movimento'),
            ),
          ),
        const SizedBox(height: 8),
        if (entries.isEmpty)
          const Text('Nenhum movimento neste período.')
        else
          for (final entry in entries)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: onEditMovement == null
                    ? null
                    : () => onEditMovement!(
                        (ledger['entries'] as List? ?? const [])
                            .cast<Map<String, dynamic>>()
                            .firstWhere(
                              (source) => source['id'] == entry['sourceId'],
                            ),
                      ),
                leading: NeoIcon(NeoSymbol.wallet),
                title: Text('${entry['description'] ?? 'Reserva'}'),
                subtitle: Text(
                  '${_date('${entry['date']}')} • ${switch (entry['investmentKind']) {
                    'contribution' => 'Aporte',
                    'redemption' => 'Resgate',
                    'yield' => 'Rendimento',
                    _ => 'Tipo não definido',
                  }}${entry['status'] == 'settled' ? '' : ' • Pendente'}',
                ),
                trailing: Text(_money(entry['amount'] as int?, hideAmounts)),
              ),
            ),
      ],
    );
  }

  Widget _reserveView(BuildContext context) {
    final all = _movements('reserve', history: true);
    var balance = 0;
    var balanceBefore = 0;
    var unclassified = 0;
    for (final entry in all) {
      final month = '${entry['date']}'.length >= 7
          ? '${entry['date']}'.substring(0, 7)
          : '';
      if (![
        'contribution',
        'redemption',
        'yield',
      ].contains(entry['investmentKind'])) {
        unclassified++;
        continue;
      }
      final delta =
          (entry['amount'] as int? ?? 0) *
          (entry['investmentKind'] == 'redemption' ||
                  (entry['investmentKind'] == 'yield' &&
                      entry['kind'] == 'expense')
              ? -1
              : 1);
      if (month.compareTo(referenceMonth) <= 0) {
        balance += delta;
      }
      if (month.compareTo(referenceMonth) < 0) {
        balanceBefore += delta;
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeoSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Reserva de emergência',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text('Variação identificada nos movimentos'),
              Text(
                _money(balance, hideAmounts),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                'Aportes + rendimentos − resgates pagos ou recebidos. Não inclui pendências nem saldos sem lançamento. Cadastre os movimentos anteriores para representar sua reserva inteira.',
              ),
              Text(
                'Variação anterior registrada: ${_money(balanceBefore, hideAmounts)}',
              ),
              if (unclassified > 0)
                Text(
                  '$unclassified movimento(s) com tipo não definido fora do saldo. Toque para revisar.',
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _movementList(context, 'reserve'),
      ],
    );
  }
}
