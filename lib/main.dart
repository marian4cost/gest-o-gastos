import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_update.dart';
import 'charts.dart';
import 'finance.dart';
import 'import_plan.dart';
import 'local_backup.dart';
import 'sheet_reader.dart';
import 'statement_page.dart';

typedef Record = Map<String, dynamic>;
final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
String brl(int cents) => _currency.format(cents / 100);
String iso(DateTime value) => DateFormat('yyyy-MM-dd').format(value);
String dateLabel(String value) =>
    DateFormat('dd/MM/yyyy').format(DateTime.parse(value));
String monthLabel(String value) =>
    DateFormat.yMMMM('pt_BR').format(DateTime.parse('$value-01'));
String moneyInput(Object? amount) =>
    amount is int ? (amount / 100).toStringAsFixed(2).replaceAll('.', ',') : '';
String newId() => List.generate(
  16,
  (_) => Random.secure().nextInt(256),
).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

Record emptyLedger() => {
  'entries': [],
  'cards': [],
  'purchases': [],
  'payments': [],
};
List<Record> records(Record ledger, String key) =>
    (ledger[key] as List).cast<Record>();

void main() => runApp(const ExpensesApp());

class ExpensesApp extends StatelessWidget {
  const ExpensesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gestão de gastos',
      debugShowCheckedModeBanner: false,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff285747)),
        scaffoldBackgroundColor: const Color(0xfff4f6ef),
        useMaterial3: true,
      ),
      home: const LedgerHome(),
    );
  }
}

class LedgerHome extends StatefulWidget {
  const LedgerHome({super.key});
  @override
  State<LedgerHome> createState() => _LedgerHomeState();
}

enum _MenuAction { checkUpdate, enableNotices, exportBackup, restoreBackup }

class _LedgerHomeState extends State<LedgerHome> with WidgetsBindingObserver {
  static const _file = MethodChannel('gastos/documentos');
  static const _notices = MethodChannel('gastos/avisos');
  static const _key = 'gastos.ledger.v2';
  final _prefs = SharedPreferencesAsync();
  Record _ledger = emptyLedger();
  String _month = monthOf(iso(DateTime.now()));
  int _page = 0;
  bool _loading = true;
  bool _storageError = false;
  bool _busy = false;
  bool _saving = false;
  Set<String>? _deletionSelection;
  bool _checkingUpdates = false;
  bool _installingUpdate = false;
  double? _downloadProgress;
  DateTime? _lastUpdateCheck;
  AppUpdate? _availableUpdate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    unawaited(_checkUpdates());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkUpdates());
  }

  Future<void> _load() async {
    try {
      final saved = await _prefs.getString(_key);
      final decoded = saved == null
          ? emptyLedger()
          : jsonDecode(saved) as Record;
      for (final key in emptyLedger().keys) {
        if (!records(decoded, key).every((record) => record['id'] is String)) {
          throw const FormatException('Registro sem identificador.');
        }
      }
      if (mounted) setState(() => _ledger = decoded);
    } catch (_) {
      if (mounted) setState(() => _storageError = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save(Record next) async {
    if (_storageError) {
      throw const FormatException('Os dados salvos estão indisponíveis.');
    }
    if (_saving) {
      throw const FormatException('Já há uma alteração sendo salva.');
    }
    _saving = true;
    try {
      await _prefs.setString(_key, jsonEncode(next));
      if (mounted) setState(() => _ledger = next);
    } finally {
      _saving = false;
    }
  }

  Record _copy() => jsonDecode(jsonEncode(_ledger)) as Record;
  void _notice(String message) {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _checkUpdates({bool manual = false}) async {
    if (_checkingUpdates || _installingUpdate) return;
    final now = DateTime.now();
    final last = _lastUpdateCheck;
    if (!manual &&
        last != null &&
        now.difference(last) < const Duration(hours: 1)) {
      return;
    }
    _checkingUpdates = true;
    _lastUpdateCheck = now;
    try {
      final release = await AppUpdates.check();
      if (!mounted) return;
      setState(() => _availableUpdate = release);
      if (manual && release == null) {
        _notice('Você já está na versão mais recente.');
      }
    } on PlatformException catch (error) {
      if (manual) {
        _notice(
          error.message ?? 'Não foi possível consultar as versões do GitHub.',
        );
      }
    } on FormatException catch (error) {
      if (manual) _notice(error.message);
    } catch (_) {
      if (manual) _notice('Não foi possível consultar as versões do GitHub.');
    } finally {
      _checkingUpdates = false;
    }
  }

  Future<void> _installUpdate() async {
    final release = _availableUpdate;
    if (release == null || _installingUpdate) return;
    setState(() {
      _installingUpdate = true;
      _downloadProgress = null;
    });
    try {
      await AppUpdates.install(
        release,
        onProgress: (value) {
          if (mounted) setState(() => _downloadProgress = value);
        },
      );
      _notice('Confirme a atualização no instalador do Android.');
    } on PlatformException catch (error) {
      _notice(
        error.message ?? 'Não foi possível abrir o instalador do Android.',
      );
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (_) {
      _notice('Não foi possível baixar a atualização.');
    } finally {
      if (mounted) setState(() => _installingUpdate = false);
    }
  }

  Future<void> _handleMenu(_MenuAction action) async {
    switch (action) {
      case _MenuAction.checkUpdate:
        return _checkUpdates(manual: true);
      case _MenuAction.enableNotices:
        try {
          await _notices.invokeMethod<void>('enable');
          _notice('Verificações de atualização agendadas pelo Android.');
        } on PlatformException catch (error) {
          _notice(error.message ?? 'Não foi possível ativar os avisos.');
        } on MissingPluginException {
          _notice(
            'Os avisos de atualização ficam disponíveis na instalação oficial.',
          );
        }
      case _MenuAction.exportBackup:
      case _MenuAction.restoreBackup:
        return _backup(restore: action == _MenuAction.restoreBackup);
    }
  }

  Future<void> _backup({required bool restore}) async {
    if (_busy || _saving || _loading || (!restore && _storageError)) return;
    setState(() => _busy = true);
    try {
      if (!restore) {
        if (await LocalBackup.exportLedger(_ledger)) {
          _notice('Cópia local salva.');
        }
        return;
      }
      final restored = await LocalBackup.importLedger();
      if (restored == null || !mounted) return;
      final entries = records(restored, 'entries').length;
      final cards = records(restored, 'cards').length;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Restaurar a cópia local?'),
          content: Text(
            'A cópia contém $entries lançamento(s) e $cards cartão(ões), além das compras e pagamentos vinculados. Ela substituirá os registros atuais neste aparelho.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restaurar'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      await _prefs.setString(_key, jsonEncode(restored));
      if (!mounted) return;
      setState(() {
        _ledger = restored;
        _storageError = false;
      });
      _notice('Cópia local restaurada.');
    } on FormatException catch (error) {
      _notice(error.message);
    } on PlatformException catch (error) {
      _notice(error.message ?? 'Não foi possível acessar a cópia local.');
    } catch (_) {
      _notice('A cópia local não pôde ser processada.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      final bytes = await _file.invokeMethod<Uint8List>('openWorkbook');
      if (bytes == null || !mounted) return;
      final rows = await compute(readWorkbook, bytes);
      if (!mounted) return;
      final plan = planImport(rows, _ledger);
      if (plan.items.isEmpty) {
        _notice(
          'Nenhuma linha de receitas, despesas ou cartão foi encontrada.',
        );
        return;
      }
      if (!mounted) return;
      final selected = await Navigator.of(context).push<Set<String>>(
        MaterialPageRoute(builder: (_) => ImportReview(plan: plan)),
      );
      if (selected == null || !mounted) return;
      await _save(plan.apply(selected));
      final importedMonths = [
        for (final item in plan.items)
          if (selected.contains(item.id) && item.record?['date'] is String)
            monthOf(item.record!['date']),
      ]..sort();
      if (mounted && importedMonths.isNotEmpty) {
        setState(() {
          _month = importedMonths.last;
          _page = 0;
        });
      }
      _notice('Importação confirmada. Confira os lançamentos e as faturas.');
    } on PlatformException catch (error) {
      _notice(error.message ?? 'O arquivo não pôde ser aberto.');
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (_) {
      _notice(
        'Não foi possível importar. Os registros existentes foram preservados.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(String key, [Record? item, FinanceStatement? bill]) async {
    if (_busy) return;
    final result = await Navigator.of(context).push<Record>(
      MaterialPageRoute(
        builder: (_) => RecordEditor(
          collection: key,
          item: item,
          cards: records(_ledger, 'cards'),
          reference: _month,
          bill: bill,
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (result['delete'] == true) {
      await _removeRecord(key, result, confirmed: true);
      return;
    }
    final next = _copy();
    final list = records(next, key);
    final index = list.indexWhere((row) => row['id'] == result['id']);
    if (index < 0) {
      list.add(result);
    } else {
      list[index] = result;
    }
    if (_rejectOverpaidBill(next)) return;
    try {
      await _save(next);
      if (mounted && item == null) {
        setState(() {
          if (key == 'entries') _month = monthOf(result['date']);
          if (key == 'purchases') _month = result['firstMonth'] as String;
          if (key != 'payments') _page = key == 'entries' ? 1 : 2;
        });
      }
    } catch (_) {
      _notice('Não foi possível salvar a alteração.');
    }
  }

  bool _rejectOverpaidBill(Record ledger) {
    if (!statements(ledger).any((bill) => bill.paid > bill.total)) return false;
    _notice('Esta alteração deixaria um pagamento acima do total da fatura.');
    return true;
  }

  Future<void> _removeRecord(
    String key,
    Record item, {
    bool confirmed = false,
  }) async {
    if (_busy || _saving) {
      _notice('Aguarde a alteração atual antes de excluir.');
      return;
    }
    final id =
        (key == 'entries' && !confirmed ? item['sourceId'] : item['id'])
            as String;
    final isCard = key == 'cards';
    if (isCard && _linkedCardIds().contains(id)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cartão com registros vinculados'),
          content: const Text(
            'Este cartão tem compras ou pagamentos vinculados. Confira esses registros nas faturas antes de excluir o cartão.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
      return;
    }
    if (!confirmed) {
      final name = item[isCard ? 'name' : 'description'];
      final message = item['recurring'] == true
          ? 'Excluir “$name” também remove todas as suas ocorrências mensais.'
          : '“$name” será removido dos seus registros.';
      if (!await _confirmDeletion(
        isCard ? 'Excluir cartão?' : 'Excluir lançamento?',
        message,
      )) {
        return;
      }
    }
    await _deleteRecords(key, {id});
  }

  Future<bool> _confirmDeletion(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Excluir'),
            ),
          ],
        ),
      ) ==
      true;

  Set<Object?> _linkedCardIds() => {
    for (final key in ['purchases', 'payments'])
      for (final row in records(_ledger, key)) row['cardId'],
  };

  Future<void> _deleteSelection(String key) async {
    final ids = Set<String>.of(_deletionSelection ?? {});
    if (ids.isEmpty || _busy || _saving) return;
    final isCard = key == 'cards';
    final message = isCard
        ? 'Remover ${ids.length} cartão(ões) sem compras ou pagamentos vinculados?'
        : 'Remover ${ids.length} lançamento(s)? Lançamentos recorrentes perdem todas as ocorrências mensais.';
    if (await _confirmDeletion(
      isCard
          ? 'Excluir cartões selecionados?'
          : 'Excluir lançamentos selecionados?',
      message,
    )) {
      await _deleteRecords(key, ids);
    }
  }

  Future<void> _deleteRecords(String key, Set<String> ids) async {
    if (!mounted || _busy || _saving) return;
    if (key == 'cards' && ids.any(_linkedCardIds().contains)) {
      _notice('Um cartão selecionado tem compras ou pagamentos vinculados.');
      return;
    }
    final next = _copy();
    records(next, key).removeWhere((row) => ids.contains(row['id']));
    if (key == 'purchases' && _rejectOverpaidBill(next)) return;
    setState(() => _busy = true);
    try {
      await _save(next);
      if (mounted) setState(() => _deletionSelection = null);
      _notice(switch ((key, ids.length)) {
        ('entries', 1) => 'Lançamento excluído.',
        ('cards', 1) => 'Cartão excluído.',
        (_, 1) => 'Registro excluído.',
        _ => 'Registros excluídos.',
      });
    } catch (_) {
      _notice('Não foi possível excluir o registro.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _navigate({int? page, String? month}) {
    if (_busy) return;
    setState(() {
      _deletionSelection = null;
      _page = page ?? _page;
      _month = month ?? _month;
    });
  }

  void _toggleDeletionSelection(String id) {
    final selection = _deletionSelection;
    if (selection == null || _busy) return;
    setState(() {
      if (!selection.remove(id)) selection.add(id);
    });
  }

  Widget _deletionToolbar(String key, Set<String> eligibleIds) {
    final selection = _deletionSelection;
    if (selection == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _busy || eligibleIds.isEmpty
              ? null
              : () => setState(() => _deletionSelection = {}),
          icon: const Icon(Icons.checklist),
          label: const Text('Selecionar'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${selection.length} selecionado(s)'),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: _busy || selection.containsAll(eligibleIds)
                  ? null
                  : () => setState(() => selection.addAll(eligibleIds)),
              child: const Text('Selecionar tudo'),
            ),
            TextButton(
              onPressed: _busy || selection.isEmpty
                  ? null
                  : () => setState(selection.clear),
              child: const Text('Limpar seleção'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() => _deletionSelection = null),
              child: const Text('Sair da seleção'),
            ),
            FilledButton.icon(
              onPressed: _busy || selection.isEmpty
                  ? null
                  : () => _deleteSelection(key),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Excluir selecionados'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _toggleEntry(Record occurrence) async {
    if (_busy || _saving) return;
    final next = _copy();
    final source = records(
      next,
      'entries',
    ).firstWhere((e) => e['id'] == occurrence['sourceId']);
    final status = occurrence['status'] == 'settled' ? 'pending' : 'settled';
    if (_month == monthOf(source['date'])) {
      source['status'] = status;
    } else {
      final overrides = Map<String, dynamic>.from(
        (source['overrides'] as Map?) ?? {},
      );
      overrides[_month] = {'status': status};
      source['overrides'] = overrides;
    }
    try {
      await _save(next);
    } catch (_) {
      _notice('Não foi possível atualizar o status.');
    }
  }

  Widget _stat(String title, int cents, [String? detail]) => ListTile(
    title: Text(title),
    subtitle: detail == null ? null : Text(detail),
    trailing: Text(
      brl(cents),
      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
    ),
  );

  Widget _section(String title, List<Widget> children) => Card(
    clipBehavior: Clip.antiAlias,
    margin: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        ...children,
        const SizedBox(height: 6),
      ],
    ),
  );

  List<Widget> _overview() {
    final summary = monthSummary(_ledger, _month);
    final monthlyBills = statements(_ledger).where((b) => b.month == _month);
    final totalBills = monthlyBills.fold<int>(0, (sum, b) => sum + b.total);
    final remainingBills = monthlyBills.fold<int>(
      0,
      (sum, b) => sum + b.remaining,
    );
    final categories = summary.categories.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      _section('Orçamento do mês', [
        _stat('Saldo do mês', summary.income - summary.expenses),
        _stat('Receitas do mês', summary.income),
        _stat('Despesas do mês', summary.expenses),
      ]),
      IncomeExpenseChart(
        state: _ledger,
        month: _month,
        onMonthSelected: (month) => setState(() => _month = month),
      ),
      _section('Fluxo de caixa', [
        _stat('Entradas recebidas', summary.cashIn),
        _stat('Saídas pagas', summary.cashOut, 'Inclui pagamentos de fatura'),
        _stat('Movimento líquido', summary.cashIn - summary.cashOut),
      ]),
      _section('Cartão de crédito', [
        _stat(
          'A pagar no mês',
          remainingBills,
          'Pelo mês de vencimento da fatura',
        ),
        if (summary.income > 0)
          ListTile(
            title: const Text('Comprometimento da receita'),
            trailing: Text(
              NumberFormat.percentPattern(
                'pt_BR',
              ).format(totalBills / summary.income),
            ),
          ),
      ]),
      _section('Despesas por categoria', [
        if (categories.isEmpty)
          const ListTile(title: Text('Sem despesas neste mês.')),
        for (final category in categories)
          ListTile(
            title: Text(category.key),
            subtitle: LinearProgressIndicator(
              value: summary.expenses > 0
                  ? (category.value / summary.expenses).clamp(0.0, 1.0)
                  : 0,
              semanticsLabel: 'Proporção dos gastos do mês',
            ),
            trailing: Text(brl(category.value)),
          ),
      ]),
    ];
  }

  List<Widget> _entries() {
    final items = movements(_ledger, _month)
      ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
    final selection = _deletionSelection;
    return [
      _deletionToolbar('entries', {
        for (final item in items) item['sourceId'] as String,
      }),
      const SizedBox(height: 8),
      for (final (kind, heading) in [
        ('income', 'Receitas'),
        ('expense', 'Despesas diretas'),
      ])
        _section(heading, [
          if (!items.any((e) => e['kind'] == kind))
            const ListTile(title: Text('Nenhum lançamento neste mês.')),
          for (final e in items.where((e) => e['kind'] == kind))
            ListTile(
              leading: selection == null
                  ? null
                  : Checkbox(
                      value: selection.contains(e['sourceId']),
                      onChanged: _busy
                          ? null
                          : (_) => _toggleDeletionSelection(
                              e['sourceId'] as String,
                            ),
                      semanticLabel: e['description'] as String,
                    ),
              title: Text(e['description'] as String),
              subtitle: Text(
                [
                  dateLabel(e['date'] as String),
                  if (e['recurring'] == true) 'Mensal',
                  if ((e['category'] ?? '') != '') e['category'],
                  e['status'] == 'settled'
                      ? (kind == 'income' ? 'Recebido' : 'Pago')
                      : 'Pendente',
                ].join(' · '),
              ),
              onTap: selection != null
                  ? () => _toggleDeletionSelection(e['sourceId'] as String)
                  : () => _edit(
                      'entries',
                      records(
                        _ledger,
                        'entries',
                      ).firstWhere((r) => r['id'] == e['sourceId']),
                    ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(brl(e['amount'] as int)),
                  if (selection == null)
                    IconButton(
                      tooltip: e['status'] == 'settled'
                          ? 'Marcar pendente'
                          : 'Dar baixa neste mês',
                      icon: Icon(
                        e['status'] == 'settled'
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                      ),
                      onPressed: _busy ? null : () => _toggleEntry(e),
                    ),
                  if (selection == null)
                    IconButton(
                      tooltip: 'Excluir lançamento',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _busy
                          ? null
                          : () => _removeRecord('entries', e),
                    ),
                ],
              ),
            ),
        ]),
    ];
  }

  Widget _bill(FinanceStatement bill) {
    final day = iso(DateTime.now());
    final hasCycle =
        bill.card['closingDay'] != null && bill.card['dueDay'] != null;
    final status = bill.remaining == 0
        ? 'Paga'
        : hasCycle && bill.due.compareTo(day) < 0
        ? 'Vencida'
        : bill.paid > 0
        ? 'Parcial'
        : hasCycle && bill.closing.compareTo(day) <= 0
        ? 'Fechada'
        : hasCycle
        ? 'Aberta'
        : 'Ciclo a configurar';
    return _section('${bill.card['name']} · ${monthLabel(bill.month)}', [
      _stat(
        'Falta pagar',
        bill.remaining,
        '$status · Total ${brl(bill.total)} · Pago ${brl(bill.paid)}',
      ),
      if (hasCycle)
        ListTile(
          subtitle: Text(
            'Fecha ${dateLabel(bill.closing)} · Vence ${dateLabel(bill.due)}',
          ),
        ),
      if (bill.remaining > 0)
        ListTile(
          title: const Text('Registrar pagamento'),
          leading: const Icon(Icons.payments_outlined),
          onTap: () => _edit('payments', null, bill),
        ),
      ExpansionTile(
        title: Text('Compras e parcelas (${bill.items.length})'),
        children: [
          for (final entry in bill.items)
            ListTile(
              title: Text(entry.purchase['description'] as String),
              subtitle: Text(
                '${entry.number}/${entry.purchase['count']} · ${entry.purchase['category']}',
              ),
              trailing: Text(brl(entry.amount)),
              onTap: () => _edit('purchases', entry.purchase),
            ),
        ],
      ),
      for (final p in records(_ledger, 'payments').where(
        (p) => p['cardId'] == bill.card['id'] && p['month'] == bill.month,
      ))
        ListTile(
          title: const Text('Pagamento de fatura'),
          subtitle: Text(dateLabel(p['date'] as String)),
          trailing: Text(brl(p['amount'] as int)),
          onTap: () => _edit('payments', p, bill),
        ),
    ]);
  }

  List<Widget> _cards() {
    final cards = records(_ledger, 'cards');
    final selection = _deletionSelection;
    final linked = _linkedCardIds();
    final allBills = statements(_ledger);
    final selected = allBills.where((bill) => bill.month == _month);
    final future = allBills.where(
      (bill) => bill.month.compareTo(_month) > 0 && bill.remaining > 0,
    );
    final overdue = allBills.where(
      (bill) =>
          bill.month.compareTo(_month) < 0 &&
          bill.card['dueDay'] != null &&
          bill.due.compareTo(iso(DateTime.now())) < 0 &&
          bill.remaining > 0,
    );
    return [
      if (selection == null)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _edit('cards'),
              icon: const Icon(Icons.add),
              label: const Text('Cartão'),
            ),
            FilledButton.tonalIcon(
              onPressed: cards.isEmpty ? null : () => _edit('purchases'),
              icon: const Icon(Icons.shopping_bag_outlined),
              label: const Text('Compra no cartão'),
            ),
          ],
        ),
      const SizedBox(height: 12),
      _deletionToolbar('cards', {
        for (final card in cards)
          if (!linked.contains(card['id'])) card['id'] as String,
      }),
      if (selection != null && cards.any((card) => linked.contains(card['id'])))
        const Text(
          'Cartões com compras ou pagamentos vinculados ficam fora da seleção.',
        ),
      const SizedBox(height: 8),
      _section('Meus cartões', [
        if (cards.isEmpty)
          const ListTile(
            title: Text('Cadastre ou importe seu primeiro cartão.'),
          ),
        for (final card in cards)
          ListTile(
            leading: selection == null
                ? const Icon(Icons.credit_card)
                : Checkbox(
                    value: selection.contains(card['id']),
                    onChanged: _busy || linked.contains(card['id'])
                        ? null
                        : (_) => _toggleDeletionSelection(card['id'] as String),
                    semanticLabel: card['name'] as String,
                  ),
            title: Text(card['name'] as String),
            subtitle: Text(
              card['closingDay'] == null || card['dueDay'] == null
                  ? 'Toque para configurar fechamento e vencimento'
                  : 'Fecha dia ${card['closingDay']} · Vence dia ${card['dueDay']}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  card['limit'] == null
                      ? 'Limite a definir'
                      : brl(availableLimit(_ledger, card)),
                ),
                if (selection == null)
                  IconButton(
                    tooltip: 'Excluir cartão',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _busy
                        ? null
                        : () => _removeRecord('cards', card),
                  ),
              ],
            ),
            onTap: selection == null
                ? () => _edit('cards', card)
                : linked.contains(card['id'])
                ? null
                : () => _toggleDeletionSelection(card['id'] as String),
          ),
      ]),
      if (selection == null && selected.isEmpty)
        _section('Faturas do mês', [
          const ListTile(title: Text('Nenhuma neste mês.')),
        ]),
      if (selection == null)
        for (final bill in selected) _bill(bill),
      if (selection == null && overdue.isNotEmpty)
        _section('Vencidas de outros meses', [
          for (final bill in overdue)
            ListTile(
              title: Text(bill.card['name'] as String),
              subtitle: Text(monthLabel(bill.month)),
              trailing: Text(brl(bill.remaining)),
              onTap: () => setState(() => _month = bill.month),
            ),
        ]),
      if (selection == null && future.isNotEmpty)
        _section('Faturas futuras', [
          for (final bill in future)
            ListTile(
              title: Text(bill.card['name'] as String),
              subtitle: Text(monthLabel(bill.month)),
              trailing: Text(brl(bill.remaining)),
              onTap: () => setState(() => _month = bill.month),
            ),
        ]),
    ];
  }

  List<Widget> _analysis() {
    final results = insights(_ledger, _month);
    return [
      _section('Análise local', [
        if (results.isEmpty)
          const ListTile(
            title: Text(
              'Importe ou cadastre lançamentos para acompanhar seus gastos.',
            ),
          ),
        for (final result in results)
          ListTile(
            title: Text(result.title),
            subtitle: Text(result.detail),
            trailing: result.amount == null ? null : Text(brl(result.amount!)),
          ),
      ]),
      _section('Dados monitorados', [
        const ListTile(
          leading: Icon(Icons.description_outlined),
          title: Text('Planilhas, extratos e lançamentos manuais'),
          subtitle: Text('A análise usa os lançamentos salvos no aparelho.'),
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    const labels = [
      'Visão mensal',
      'Lançamentos',
      'Cartões e faturas',
      'Análise',
      'Extratos',
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(labels[_page]),
        actions: [
          if (_page != 4)
            IconButton(
              onPressed:
                  _busy ||
                      _loading ||
                      _storageError ||
                      _deletionSelection != null
                  ? null
                  : _import,
              tooltip: 'Importar planilha',
              icon: const Icon(Icons.upload_file),
            ),
          PopupMenuButton<_MenuAction>(
            tooltip: 'Configurações',
            onSelected: (action) => unawaited(_handleMenu(action)),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: _MenuAction.checkUpdate,
                child: Text('Verificar atualização'),
              ),
              const PopupMenuItem(
                value: _MenuAction.enableNotices,
                child: Text('Ativar avisos de atualização'),
              ),
              PopupMenuItem(
                value: _MenuAction.exportBackup,
                enabled: !_busy && !_loading && !_storageError,
                child: const Text('Exportar cópia local'),
              ),
              PopupMenuItem(
                value: _MenuAction.restoreBackup,
                enabled: !_busy && !_loading && _deletionSelection == null,
                child: const Text('Restaurar cópia local'),
              ),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _storageError
          ? const Center(child: Text('Não foi possível abrir os dados salvos.'))
          : _page == 4
          ? StatementPage(
              ledger: _ledger,
              referenceMonth: _month,
              onSave: _save,
            )
          : Column(
              children: [
                if (_busy) const LinearProgressIndicator(),
                if (_availableUpdate case final update?)
                  ListTile(
                    leading: const Icon(Icons.system_update),
                    title: Text(
                      _installingUpdate
                          ? 'Baixando atualização…'
                          : 'Versão ${update.version} disponível',
                    ),
                    subtitle: _installingUpdate
                        ? LinearProgressIndicator(
                            value: _downloadProgress,
                            semanticsLabel: 'Download da atualização',
                          )
                        : null,
                    trailing: TextButton(
                      onPressed: _installingUpdate ? null : _installUpdate,
                      child: const Text('Atualizar'),
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Mês anterior',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => _navigate(month: shiftMonth(_month, -1)),
                    ),
                    Text(
                      monthLabel(_month),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    IconButton(
                      tooltip: 'Próximo mês',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => _navigate(month: shiftMonth(_month, 1)),
                    ),
                  ],
                ),
                Expanded(
                  child: ListView(
                    key: PageStorageKey(_page),
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 88),
                    children: switch (_page) {
                      1 => _entries(),
                      2 => _cards(),
                      3 => _analysis(),
                      _ => _overview(),
                    },
                  ),
                ),
              ],
            ),
      floatingActionButton:
          _loading ||
              _storageError ||
              _busy ||
              _page == 4 ||
              _deletionSelection != null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _edit('entries'),
              icon: const Icon(Icons.add),
              label: const Text('Lançamento'),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _page,
        onDestinationSelected: (index) => _navigate(page: index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            label: 'Resumo',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'Lançamentos',
          ),
          NavigationDestination(
            icon: Icon(Icons.credit_card),
            label: 'Cartões',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            label: 'Análise',
          ),
          NavigationDestination(
            icon: Icon(Icons.request_page_outlined),
            label: 'Extratos',
          ),
        ],
      ),
    );
  }
}

class ImportReview extends StatefulWidget {
  const ImportReview({super.key, required this.plan});
  final ImportPlan plan;

  @override
  State<ImportReview> createState() => _ImportReviewState();
}

class _ImportReviewState extends State<ImportReview> {
  late final Set<String> selected = {
    for (final item in widget.plan.items)
      if (item.selectable && item.selectedByDefault) item.id,
  };
  bool pendingOnly = false;

  void _confirm() {
    try {
      widget.plan.apply(selected);
      Navigator.pop(context, selected);
    } on FormatException catch (error) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.plan.items.where((item) => !item.selectable).length;
    final visible = widget.plan.items
        .where((item) => !pendingOnly || !item.selectable)
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Prévia da importação')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              '${selected.length} selecionado(s) · $pending fora da importação',
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'Confira os meses das parcelas e o vínculo dos pagamentos. A prévia ainda não foi salva.',
            ),
          ),
          SwitchListTile(
            title: const Text('Mostrar só itens fora da importação'),
            value: pendingOnly,
            onChanged: (value) => setState(() => pendingOnly = value),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: visible.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, index) {
                final item = visible[index];
                if (!item.selectable) {
                  return ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(item.title),
                    subtitle: Text(item.detail),
                  );
                }
                return CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  value: selected.contains(item.id),
                  onChanged: (value) => setState(() {
                    if (value == true) {
                      selected.add(item.id);
                    } else {
                      selected.remove(item.id);
                    }
                  }),
                  title: Text(item.title),
                  subtitle: Text(item.detail),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: selected.isEmpty ? null : _confirm,
          child: const Text('Confirmar importação'),
        ),
      ),
    );
  }
}

class RecordEditor extends StatefulWidget {
  const RecordEditor({
    super.key,
    required this.collection,
    this.item,
    required this.cards,
    required this.reference,
    this.bill,
  });
  final String collection;
  final Record? item;
  final List<Record> cards;
  final String reference;
  final FinanceStatement? bill;

  @override
  State<RecordEditor> createState() => _RecordEditorState();
}

class _RecordEditorState extends State<RecordEditor> {
  final _form = GlobalKey<FormState>();
  final Map<String, TextEditingController> _fields = {};
  late String _kind;
  late String _status;
  late String _date;
  late String _card;
  late bool _recurring;
  String? _error;

  String _defaultDate() {
    final now = iso(DateTime.now());
    return monthOf(now) == widget.reference ? now : '${widget.reference}-01';
  }

  @override
  void initState() {
    super.initState();
    final item = widget.item ?? {};
    _kind = item['kind'] as String? ?? 'expense';
    _status = item['status'] as String? ?? 'settled';
    _recurring = item['recurring'] == true;
    _date =
        item['date'] as String? ??
        (widget.collection == 'payments'
            ? iso(DateTime.now())
            : _defaultDate());
    _card =
        item['cardId'] as String? ??
        (widget.cards.isEmpty ? '' : widget.cards.first['id'] as String);
    for (final key in [
      'description',
      'type',
      'method',
      'party',
      'category',
      'name',
      'closingDay',
      'dueDay',
      'count',
      'firstMonth',
    ]) {
      _fields[key] = TextEditingController(
        text: item[key]?.toString() ?? (key == 'count' ? '1' : ''),
      );
    }
    _fields['amount'] = TextEditingController(
      text: moneyInput(item['amount'] ?? widget.bill?.remaining),
    );
    _fields['limit'] = TextEditingController(text: moneyInput(item['limit']));
    if (widget.collection == 'purchases' && widget.item == null) {
      _suggestMonth();
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String _value(String name) => _fields[name]!.text.trim();
  Record? get _selectedCard =>
      widget.cards.where((card) => card['id'] == _card).firstOrNull;

  void _suggestMonth() {
    final card = _selectedCard;
    _fields['firstMonth']!.text =
        card == null || card['closingDay'] == null || card['dueDay'] == null
        ? monthOf(_date)
        : firstStatement(card, _date);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (picked != null && mounted) {
      setState(() {
        _date = iso(picked);
        if (widget.collection == 'purchases') _suggestMonth();
      });
    }
  }

  Widget _text(
    String name,
    String label, {
    bool required = false,
    bool numeric = false,
    String? helper,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: _fields[name],
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        textCapitalization: numeric
            ? TextCapitalization.none
            : TextCapitalization.sentences,
        maxLength: 120,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          labelText: label,
          counterText: '',
          helperText: helper,
          helperMaxLines: 3,
        ),
        validator: required
            ? (value) => value == null || value.trim().isEmpty
                  ? 'Preencha este campo.'
                  : null
            : null,
      ),
    );
  }

  Widget _dropdown(
    String label,
    String value,
    List<(String, String)> options,
    ValueChanged<String> onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
      ),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option.$1, child: Text(option.$2)),
      ],
      onChanged: (updated) {
        if (updated != null) setState(() => onChanged(updated));
      },
    ),
  );

  int _money(String key, {bool allowZero = false}) {
    final amount = parseMoney(_value(key));
    if (amount == null || amount < (allowZero ? 0 : 1)) {
      throw FormatException(
        allowZero
            ? 'Informe um limite válido.'
            : 'Informe um valor acima de R\$ 0,00.',
      );
    }
    return amount;
  }

  int _day(String key) {
    final day = int.tryParse(_value(key));
    if (day == null || day < 1 || day > 31) {
      throw const FormatException('Use dias entre 1 e 31.');
    }
    return day;
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final item = widget.item ?? {};
    final id = item['id'] ?? newId();
    try {
      late final Record out;
      switch (widget.collection) {
        case 'cards':
          out = {
            ...item,
            'id': id,
            'name': _value('name'),
            'limit': _money('limit', allowZero: true),
            'closingDay': _day('closingDay'),
            'dueDay': _day('dueDay'),
          };
        case 'purchases':
          final amount = _money('amount');
          final count = int.tryParse(_value('count')) ?? 0;
          final first = _value('firstMonth');
          if (count < 1 || count > 120 || count > amount) {
            throw const FormatException(
              'Use de 1 a 120 parcelas de pelo menos um centavo.',
            );
          }
          if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(first) ||
              first.compareTo(monthOf(_date)) < 0) {
            throw const FormatException(
              'Use AAAA-MM, no mês da compra ou depois.',
            );
          }
          out = {
            ...item,
            'id': id,
            'cardId': _card,
            'date': _date,
            'description': _value('description'),
            'category': _value('category').isEmpty
                ? categorize(
                        _value('description'),
                        card: _selectedCard?['name'] as String?,
                      ) ??
                      'Outros'
                : _value('category'),
            'amount': amount,
            'count': count,
            'firstMonth': first,
          };
        case 'payments':
          final bill = widget.bill!;
          final amount = _money('amount');
          if (amount > bill.remaining + ((item['amount'] ?? 0) as int)) {
            throw const FormatException(
              'O pagamento supera o saldo da fatura.',
            );
          }
          if (_date.compareTo(iso(DateTime.now())) > 0) {
            throw const FormatException(
              'Use a data em que o pagamento foi realizado.',
            );
          }
          out = {
            ...item,
            'id': id,
            'cardId': bill.card['id'],
            'month': bill.month,
            'date': _date,
            'amount': amount,
          };
        default:
          final description = _value('description');
          final category = _value('category');
          out = {
            ...item,
            'id': id,
            'kind': _kind,
            'date': _date,
            'description': description,
            'amount': _money('amount'),
            'type': _value('type'),
            'method': _value('method'),
            'party': _kind == 'income' ? _value('party') : '',
            'category': _kind == 'expense'
                ? (category.isEmpty
                      ? categorize(description) ?? 'Outros'
                      : category)
                : '',
            'status': _status,
            'recurring': _recurring,
            'overrides': _recurring && item['date'] == _date
                ? item['overrides']
                : null,
          };
      }
      Navigator.pop(context, out);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover registro?'),
        content: const Text(
          'Parcelas da compra ou ocorrências mensais do lançamento também serão removidas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      Navigator.pop(context, {'id': widget.item!['id'], 'delete': true});
    }
  }

  @override
  Widget build(BuildContext context) {
    final collection = widget.collection;
    final title = switch (collection) {
      'cards' => 'Cartão',
      'purchases' => 'Compra no cartão',
      'payments' => 'Pagamento de fatura',
      _ => 'Lançamento',
    };
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (collection == 'cards') ...[
              _text('name', 'Nome do cartão', required: true),
              _text(
                'limit',
                'Limite total (R\$)',
                required: true,
                numeric: true,
              ),
              _text(
                'closingDay',
                'Dia de fechamento',
                required: true,
                numeric: true,
              ),
              _text(
                'dueDay',
                'Dia de vencimento',
                required: true,
                numeric: true,
              ),
            ] else ...[
              if (collection == 'entries')
                _dropdown('Movimento', _kind, [
                  ('expense', 'Despesa direta'),
                  ('income', 'Receita'),
                ], (value) => _kind = value),
              if (collection == 'purchases')
                _dropdown(
                  'Cartão',
                  _card,
                  [
                    for (final card in widget.cards)
                      (card['id'] as String, card['name'] as String),
                  ],
                  (value) {
                    _card = value;
                    _suggestMonth();
                  },
                ),
              if (collection == 'payments')
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '${widget.bill!.card['name']} · ${monthLabel(widget.bill!.month)}',
                  ),
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.event_outlined),
                label: Text('Data: ${dateLabel(_date)}'),
                onPressed: _pickDate,
              ),
              const SizedBox(height: 12),
              if (collection != 'payments')
                _text('description', 'Descrição', required: true),
              _text(
                'amount',
                collection == 'purchases' ? 'Valor total (R\$)' : 'Valor (R\$)',
                required: true,
                numeric: true,
              ),
              if (collection == 'purchases' ||
                  collection == 'entries' && _kind == 'expense')
                _text(
                  'category',
                  'Categoria',
                  helper:
                      'Se vazio, sugerimos uma categoria quando há correspondência.',
                ),
              if (collection == 'entries') ...[
                _text('type', 'Tipo'),
                _text('method', 'Modo'),
                if (_kind == 'income') _text('party', 'Fonte / pagador'),
                _dropdown('Status', _status, [
                  ('settled', 'Recebido ou pago'),
                  ('pending', 'Pendente'),
                ], (value) => _status = value),
                SwitchListTile(
                  title: const Text('Repetir mensalmente'),
                  value: _recurring,
                  onChanged: (value) => setState(() => _recurring = value),
                ),
                if (_kind == 'expense')
                  const Text(
                    'Registre compras e pagamentos de fatura em Cartões.',
                  ),
              ],
              if (collection == 'purchases') ...[
                _text(
                  'count',
                  'Número de parcelas',
                  required: true,
                  numeric: true,
                ),
                _text(
                  'firstMonth',
                  'Primeira fatura (AAAA-MM)',
                  required: true,
                  helper: 'Informe o mês de vencimento da primeira parcela.',
                ),
              ],
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            FilledButton(onPressed: _submit, child: const Text('Salvar')),
            if (widget.item != null)
              TextButton(
                onPressed: _delete,
                child: const Text('Remover registro'),
              ),
          ],
        ),
      ),
    );
  }
}
