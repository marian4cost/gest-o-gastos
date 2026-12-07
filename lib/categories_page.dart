import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'category_management.dart';
import 'design_system.dart';

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({
    super.key,
    required this.ledger,
    required this.month,
    required this.hideAmounts,
    required this.onSave,
  });
  final Map<String, dynamic> ledger;
  final String month;
  final bool hideAmounts;
  final Future<void> Function(Map<String, dynamic>) onSave;
  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  late Map<String, dynamic> _ledger = widget.ledger;
  final _selected = <String>{};
  String? _filter;
  bool _saving = false;
  String? _error;
  String _money(int value) => widget.hideAmounts
      ? 'R\$ ••••'
      : NumberFormat.currency(
          locale: 'pt_BR',
          symbol: 'R\$',
        ).format(value / 100);

  Future<void> _save(Map<String, dynamic> updated) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(updated);
      if (!mounted) return;
      setState(() {
        _ledger = updated;
        _selected.clear();
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Não foi possível salvar. Seus dados foram preservados. Tente novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<String?> _newName() => showDialog<String>(
    context: context,
    builder: (context) => _CategoryNameDialog(ledger: _ledger),
  );

  Future<void> _create() async {
    final name = await _newName();
    if (name != null && mounted) await _save(createCategory(_ledger, name));
  }

  Future<void> _assign(List<CategoryExpense> expenses) async {
    final selected = expenses.where((e) => _selected.contains(e.key)).toList();
    if (selected.isEmpty) return;
    final name = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .65,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                'Atribuir categoria a ${selected.length} lançamento(s)',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (selected.any((e) => e.installment != null))
                const Text(
                  'Compras parceladas: a categoria será aplicada à compra e a todas as suas parcelas.',
                ),
              if (selected.any((e) => e.recurring))
                const Text(
                  'Despesas recorrentes: a alteração vale somente para este mês.',
                ),
              const SizedBox(height: 12),
              ListTile(
                leading: const NeoIcon(NeoSymbol.add),
                title: const Text('Nova categoria'),
                onTap: () => Navigator.pop(context, ''),
              ),
              for (final category in categoryNames(_ledger))
                ListTile(
                  title: Text(category),
                  onTap: () => Navigator.pop(context, category),
                ),
            ],
          ),
        ),
      ),
    );
    if (name == null || !mounted) return;
    var updated = _ledger;
    var chosen = name;
    if (name == '') {
      final created = await _newName();
      if (created == null || !mounted) return;
      chosen = created;
      updated = createCategory(updated, chosen);
    }
    await _save(assignCategory(updated, widget.month, selected, chosen));
  }

  @override
  Widget build(BuildContext context) {
    final expenses = categoryExpenses(_ledger, widget.month);
    final groups = <String, int>{
      'Sem categoria': 0,
      for (final name in categoryNames(_ledger)) name: 0,
    };
    for (final item in expenses) {
      groups[item.category] = (groups[item.category] ?? 0) + item.amount;
    }
    final visible = expenses
        .where((e) => _filter == null || e.category == _filter)
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Organizar categorias')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Gastos de ${widget.month}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Revise os lançamentos sem categoria e distribua seus gastos. “Outros” de versões anteriores aparece em “Sem categoria”.',
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _saving ? null : _create,
              icon: const NeoIcon(NeoSymbol.add),
              label: const Text('Nova categoria'),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_saving) const LinearProgressIndicator(),
            const SizedBox(height: 12),
            NeoSurface(
              child: Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('Todos os gastos'),
                      selected: _filter == null,
                      trailing: Text(
                        _money(
                          expenses.fold<int>(0, (sum, e) => sum + e.amount),
                        ),
                      ),
                      onTap: _saving
                          ? null
                          : () => setState(() {
                              _filter = null;
                              _selected.clear();
                            }),
                    ),
                    for (final group in groups.entries)
                      ListTile(
                        title: Text(group.key),
                        selected: _filter == group.key,
                        subtitle: Text(
                          '${expenses.where((e) => e.category == group.key).length} lançamento(s)',
                        ),
                        trailing: Text(_money(group.value)),
                        onTap: _saving
                            ? null
                            : () => setState(() {
                                _filter = group.key;
                                _selected.clear();
                              }),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              _filter ?? 'Lançamentos do mês',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Nenhum gasto nesta categoria no mês selecionado.'),
              ),
            if (visible.isNotEmpty) ...[
              CheckboxListTile(
                title: const Text('Selecionar todos'),
                value: visible.every((e) => _selected.contains(e.key)),
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                        if (value == true) {
                          _selected.addAll(visible.map((e) => e.key));
                        } else {
                          _selected.removeAll(visible.map((e) => e.key));
                        }
                      }),
              ),
              for (final item in visible)
                CheckboxListTile(
                  value: _selected.contains(item.key),
                  title: Text(item.description),
                  subtitle: Text(
                    '${item.category}${item.installment == null ? '' : ' · Parcela ${item.installment}'}${item.recurring ? ' · Recorrente' : ''}',
                  ),
                  secondary: Text(_money(item.amount)),
                  onChanged: _saving
                      ? null
                      : (value) => setState(() {
                          if (value == true) {
                            _selected.add(item.key);
                          } else {
                            _selected.remove(item.key);
                          }
                        }),
                ),
              FilledButton.icon(
                onPressed: _saving || _selected.isEmpty
                    ? null
                    : () => _assign(expenses),
                icon: const NeoIcon(NeoSymbol.edit),
                label: Text('Atribuir categoria (${_selected.length})'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryNameDialog extends StatefulWidget {
  const _CategoryNameDialog({required this.ledger});
  final Map<String, dynamic> ledger;
  @override
  State<_CategoryNameDialog> createState() => _CategoryNameDialogState();
}

class _CategoryNameDialogState extends State<_CategoryNameDialog> {
  final _controller = TextEditingController();
  String? _error;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      createCategory(widget.ledger, _controller.text);
      Navigator.pop(
        context,
        _controller.text.trim().replaceAll(RegExp(r'\s+'), ' '),
      );
    } on ArgumentError catch (error) {
      setState(() => _error = error.message.toString());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nova categoria'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(labelText: 'Nome', errorText: _error),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Criar')),
    ],
  );
}
