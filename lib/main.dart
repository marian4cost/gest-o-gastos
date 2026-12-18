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
import 'app_preferences.dart';
import 'dashboard_views.dart';
import 'design_system.dart';
import 'profile_page.dart';
import 'finance.dart';
import 'import_plan.dart';
import 'local_backup.dart';
import 'sheet_reader.dart';
import 'statement_page.dart';
import 'categories_page.dart';
import 'emergency_reserve_page.dart';

typedef Record = Map<String, dynamic>;
final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
String brl(int cents) => AppPreferences.instance.hideAmounts
    ? 'R\$ ••••'
    : _currency.format(cents / 100);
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

class ExpensesApp extends StatefulWidget {
  const ExpensesApp({super.key});
  @override
  State<ExpensesApp> createState() => _ExpensesAppState();
}

class _ExpensesAppState extends State<ExpensesApp> {
  final _preferences = AppPreferences.instance;
  bool _preferencesReady = false;
  @override
  void initState() {
    super.initState();
    unawaited(_loadPreferences());
  }

  Future<void> _loadPreferences() async {
    try {
      await _preferences.load();
    } catch (_) {
      // The ledger stays independently available when preferences cannot load.
    } finally {
      if (mounted) setState(() => _preferencesReady = true);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _preferences,
    builder: (context, _) => MaterialApp(
      title: 'Gestão de gastos',
      debugShowCheckedModeBanner: false,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: neoTheme(Brightness.light),
      darkTheme: neoTheme(Brightness.dark),
      themeMode: _preferences.themeMode,
      home: _preferencesReady
          ? const LedgerHome()
          : const Scaffold(body: Center(child: CircularProgressIndicator())),
    ),
  );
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
  Record get _analysisLedger =>
      analysisLedgerForProfile(_ledger, _preferences.name);
  String _month = monthOf(iso(DateTime.now()));
  int _page = 0;
  int _expensesTab = 0;
  bool _importingStatement = false;
  bool _allStatements = true;
  final _preferences = AppPreferences.instance;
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
    _preferences.addListener(_preferencesChanged);
    unawaited(_load());
    unawaited(_checkUpdates());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _preferences.removeListener(_preferencesChanged);
    super.dispose();
  }

  void _preferencesChanged() {
    if (mounted) setState(() {});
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
      for (final key in [
        'categories',
        'investmentPositions',
        'investmentSnapshots',
        'investmentNotes',
      ]) {
        decoded.putIfAbsent(key, () => <dynamic>[]);
        if (decoded[key] is! List) {
          throw const FormatException('Coleção inválida.');
        }
      }
      if (mounted) setState(() => _ledger = classifyLedgerInvestments(decoded));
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
      final persistent = Map<String, dynamic>.from(next)
        ..remove('_profileName');
      final classified = classifyLedgerInvestments(persistent);
      await _prefs.setString(_key, jsonEncode(classified));
      if (mounted) setState(() => _ledger = classified);
      _feedback();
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

  Future<void> _edit(
    String key, [
    Record? item,
    FinanceStatement? bill,
    Record? defaults,
  ]) async {
    if (_busy) return;
    final result = await Navigator.of(context).push<Record>(
      MaterialPageRoute(
        builder: (_) => RecordEditor(
          collection: key,
          item: item,
          cards: records(_ledger, 'cards'),
          reference: _month,
          bill: bill,
          defaults: defaults,
          ownNames: ownTransferNames(_analysisLedger),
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
          if (key != 'payments') {
            if (key == 'entries') {
              final reserve = investmentGroupOf(result) == 'reserve';
              _page = reserve ? 2 : 1;
              if (reserve) _expensesTab = 2;
            } else {
              _page = 2;
              _expensesTab = 1;
            }
          }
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
          icon: const NeoIcon(NeoSymbol.check),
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
              icon: const NeoIcon(NeoSymbol.trash),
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

  Widget _stat(String title, int cents, [String? detail]) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 6),
        Text(brl(cents), style: Theme.of(context).textTheme.headlineMedium),
        if (detail != null) ...[
          const SizedBox(height: 6),
          Text(detail, style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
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

  List<Widget> _entries({bool investments = false}) {
    final items =
        movements(
            _ledger,
            _month,
          ).where((item) => isInvestmentEntry(item) == investments).toList()
          ..sort(
            (a, b) => (b['date'] as String).compareTo(a['date'] as String),
          );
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
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      dateLabel(e['date'] as String),
                      if (e['recurring'] == true) 'Mensal',
                      if (isOwnTransfer(
                        e,
                        names: ownTransferNames(_analysisLedger),
                      ))
                        'Transferência própria · fora de ganhos/gastos',
                      if ((e['category'] ?? '') != '') e['category'],
                      e['status'] == 'settled'
                          ? (kind == 'income' ? 'Recebido' : 'Pago')
                          : 'Pendente',
                    ].join(' · '),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    brl(e['amount'] as int),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: kind == 'income'
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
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
                  if (selection == null)
                    IconButton(
                      tooltip: e['status'] == 'settled'
                          ? 'Marcar pendente'
                          : 'Dar baixa neste mês',
                      icon: NeoIcon(
                        e['status'] == 'settled'
                            ? NeoSymbol.check
                            : NeoSymbol.calendar,
                      ),
                      onPressed: _busy ? null : () => _toggleEntry(e),
                    ),
                  if (selection == null)
                    IconButton(
                      tooltip: 'Excluir lançamento',
                      icon: const NeoIcon(NeoSymbol.trash),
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
          leading: const NeoIcon(NeoSymbol.wallet),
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
              icon: const NeoIcon(NeoSymbol.add),
              label: const Text('Cartão'),
            ),
            FilledButton.tonalIcon(
              onPressed: cards.isEmpty ? null : () => _edit('purchases'),
              icon: const NeoIcon(NeoSymbol.wallet),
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
                ? const NeoIcon(NeoSymbol.card)
                : Checkbox(
                    value: selection.contains(card['id']),
                    onChanged: _busy || linked.contains(card['id'])
                        ? null
                        : (_) => _toggleDeletionSelection(card['id'] as String),
                    semanticLabel: card['name'] as String,
                  ),
            title: Text(card['name'] as String),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card['closingDay'] == null || card['dueDay'] == null
                      ? 'Toque para configurar fechamento e vencimento'
                      : 'Fecha dia ${card['closingDay']} · Vence dia ${card['dueDay']}',
                ),
                const SizedBox(height: 6),
                Text(
                  card['limit'] == null || card['limitUnknown'] == true
                      ? 'Limite a definir'
                      : 'Disponível ${brl(availableLimit(_ledger, card))}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
            trailing: selection != null
                ? null
                : IconButton(
                    tooltip: 'Excluir cartão',
                    icon: const NeoIcon(NeoSymbol.trash),
                    onPressed: _busy
                        ? null
                        : () => _removeRecord('cards', card),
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

  void _feedback() {
    if (_preferences.haptics) unawaited(HapticFeedback.selectionClick());
    if (_preferences.sounds) unawaited(SystemSound.play(SystemSoundType.click));
  }

  Future<void> _togglePrivacy() async {
    try {
      await _preferences.update(hideAmounts: !_preferences.hideAmounts);
      _feedback();
    } catch (_) {
      _notice('Não foi possível salvar a preferência de privacidade.');
    }
  }

  Future<void> _pickMonth() async {
    final chosen = await showDatePicker(
      context: context,
      initialDate: DateTime.parse('$_month-01'),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
      helpText: 'Escolha o mês pelo calendário',
    );
    if (chosen != null && mounted) _navigate(month: monthOf(iso(chosen)));
  }

  Future<void> _cashEntry() async {
    final kind = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Dinheiro físico',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const NeoIcon(NeoSymbol.download),
                title: const Text('Adicionar entrada'),
                onTap: () => Navigator.pop(context, 'income'),
              ),
              ListTile(
                leading: const NeoIcon(NeoSymbol.upload),
                title: const Text('Adicionar saída'),
                onTap: () => Navigator.pop(context, 'expense'),
              ),
            ],
          ),
        ),
      ),
    );
    if (kind != null && mounted) {
      await _edit('entries', null, null, {'kind': kind, 'method': 'Dinheiro'});
    }
  }

  void _openStatements({bool importing = false}) {
    setState(() {
      _deletionSelection = null;
      _importingStatement = importing;
      _page = 4;
    });
  }

  Widget _activityFeed({bool all = false}) => ActivityFeed(
    ledger: _analysisLedger,
    month: all ? null : _month,
    hideAmounts: _preferences.hideAmounts,
    onEntry: (entry) => _edit('entries', entry),
    onPurchase: (entry) => _edit('purchases', entry),
    onPayment: (entry, bill) => _edit('payments', entry, bill),
  );

  Widget _monthSelector() => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Mês anterior',
          onPressed: () => _navigate(month: shiftMonth(_month, -1)),
          icon: const NeoIcon(NeoSymbol.back, size: 18),
        ),
        Expanded(
          child: TextButton.icon(
            onPressed: _pickMonth,
            icon: const NeoIcon(NeoSymbol.calendar, size: 17),
            label: Text(
              monthLabel(_month),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Próximo mês',
          onPressed: () => _navigate(month: shiftMonth(_month, 1)),
          icon: const NeoIcon(NeoSymbol.arrowRight, size: 18),
        ),
      ],
    ),
  );

  List<Widget> _expenses() => [
    SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, label, symbol) in [
            (0, 'Contas gerais', NeoSymbol.bank),
            (1, 'Cartão', NeoSymbol.card),
            (2, 'Reserva', NeoSymbol.wallet),
          ])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(label),
                avatar: NeoIcon(symbol, size: 17),
                showCheckmark: false,
                selected: _expensesTab == i,
                onSelected: (_) => setState(() {
                  _expensesTab = i;
                  _deletionSelection = null;
                }),
              ),
            ),
        ],
      ),
    ),
    const SizedBox(height: 22),
    if (_expensesTab == 0) ..._entries(),
    if (_expensesTab == 1) ..._cards(),
    if (_expensesTab == 2)
      EmergencyReservePage(
        ledger: _analysisLedger,
        hideAmounts: _preferences.hideAmounts,
        referenceMonth: _month,
        onAddMovement: () => _edit('entries', null, null, {
          'accountGroup': 'investment',
          'investmentGroup': 'reserve',
          'category': 'Reserva de emergência',
        }),
        onEditMovement: (entry) => _edit('entries', entry),
      ),
  ];

  Future<void> _openCategories() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => CategoriesPage(
        ledger: _analysisLedger,
        month: _month,
        hideAmounts: _preferences.hideAmounts,
        onSave: _save,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = [
      'Início',
      'Atividades',
      'Gastos',
      'Perfil',
      'Extratos',
    ][_page];
    final isHome = _page == 0;
    final canWrite = !_loading && !_storageError && !_busy;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: isHome ? 82 : 70,
        leadingWidth: isHome ? 80 : 56,
        leading: isHome
            ? Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
                child: Semantics(
                  label: 'Abrir perfil',
                  button: true,
                  child: InkWell(
                    onTap: () => _navigate(page: 3),
                    borderRadius: BorderRadius.circular(30),
                    child: ProfileAvatar(preferences: _preferences, size: 50),
                  ),
                ),
              )
            : _page == 4
            ? IconButton(
                tooltip: 'Voltar ao perfil',
                onPressed: () => _navigate(page: 3),
                icon: const NeoIcon(NeoSymbol.back),
              )
            : null,
        automaticallyImplyLeading: false,
        title: Text(
          isHome ? 'Gestão de gastos' : title,
          style: TextStyle(
            fontSize: isHome ? 18 : 26,
            fontWeight: FontWeight.w700,
            letterSpacing: -.7,
          ),
        ),
        actions: [
          if (_page != 3)
            IconButton(
              tooltip: _preferences.hideAmounts
                  ? 'Mostrar valores'
                  : 'Ocultar valores',
              onPressed: _togglePrivacy,
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                transitionBuilder: (child, animation) =>
                    ScaleTransition(scale: animation, child: child),
                child: NeoIcon(
                  _preferences.hideAmounts ? NeoSymbol.eyeOff : NeoSymbol.eye,
                  key: ValueKey(_preferences.hideAmounts),
                ),
              ),
            ),
          if (_page == 1 || _page == 2)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: IconButton.filled(
                tooltip: 'Adicionar lançamento',
                onPressed: canWrite ? () => _edit('entries') : null,
                icon: const NeoIcon(NeoSymbol.add, size: 22),
              ),
            ),
          if (_page == 0) const SizedBox(width: 12),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _storageError
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Não foi possível abrir os dados salvos.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _backup(restore: true),
                      icon: const NeoIcon(NeoSymbol.download),
                      label: const Text('Restaurar cópia'),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                if (_busy) const LinearProgressIndicator(),
                if (_availableUpdate case final update?)
                  ListTile(
                    leading: const NeoIcon(NeoSymbol.download),
                    title: Text(
                      _installingUpdate
                          ? 'Baixando atualização…'
                          : 'Versão ${update.version} disponível',
                    ),
                    subtitle: _installingUpdate
                        ? LinearProgressIndicator(value: _downloadProgress)
                        : null,
                    trailing: TextButton(
                      onPressed: _installingUpdate ? null : _installUpdate,
                      child: const Text('Atualizar'),
                    ),
                  ),
                Expanded(
                  child: switch (_page) {
                    3 => ProfilePage(
                      preferences: _preferences,
                      onStatements: () => _openStatements(),
                      onExport: () => _backup(restore: false),
                      onRestore: () => _backup(restore: true),
                      onCheckUpdate: () => _checkUpdates(manual: true),
                      onEnableNotices: () =>
                          _handleMenu(_MenuAction.enableNotices),
                    ),
                    4 => Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                          child: Row(
                            children: [
                              for (final (importing, label) in [
                                (false, 'Histórico'),
                                (true, 'Importar extrato'),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(label),
                                    showCheckmark: false,
                                    selected: _importingStatement == importing,
                                    onSelected: (_) => setState(
                                      () => _importingStatement = importing,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: _importingStatement
                              ? StatementPage(
                                  ledger: _analysisLedger,
                                  referenceMonth: _month,
                                  onSave: _save,
                                )
                              : ListView(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    0,
                                    20,
                                    24,
                                  ),
                                  children: [
                                    SwitchListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: const Text('Todos os meses'),
                                      value: _allStatements,
                                      onChanged: (value) => setState(
                                        () => _allStatements = value,
                                      ),
                                    ),
                                    if (!_allStatements) _monthSelector(),
                                    _activityFeed(all: _allStatements),
                                    const SizedBox(height: 18),
                                    OutlinedButton.icon(
                                      onPressed: _import,
                                      icon: const NeoIcon(
                                        NeoSymbol.upload,
                                        size: 18,
                                      ),
                                      label: const Text(
                                        'Importar planilha XLSX',
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                    _ => ListView(
                      key: PageStorageKey('screen-$_page'),
                      padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
                      children: [
                        _monthSelector(),
                        if (_page == 0)
                          HomeDashboard(
                            ledger: _analysisLedger,
                            month: _month,
                            name: _preferences.name,
                            hideAmounts: _preferences.hideAmounts,
                            onCards: () => setState(() {
                              _page = 2;
                              _expensesTab = 1;
                            }),
                            onStatements: () =>
                                _openStatements(importing: true),
                            onCash: _cashEntry,
                            onCategories: _openCategories,
                          ),
                        if (_page == 1) _activityFeed(),
                        if (_page == 2) ..._expenses(),
                      ],
                    ),
                  },
                ),
              ],
            ),
      bottomNavigationBar: NeoNavigation(
        index: _page == 4 ? 3 : _page,
        onSelected: (page) {
          _feedback();
          _navigate(page: page);
        },
      ),
      backgroundColor: colors.brightness == Brightness.dark
          ? const Color(0xff101217)
          : null,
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
                    leading: const NeoIcon(NeoSymbol.shield),
                    title: Text(item.title),
                    subtitle: Text(
                      AppPreferences.instance.hideAmounts
                          ? 'Valores ocultos'
                          : item.detail,
                    ),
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
                  subtitle: Text(
                    AppPreferences.instance.hideAmounts
                        ? 'Valores ocultos'
                        : item.detail,
                  ),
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
    this.defaults,
    this.ownNames = const [],
  });
  final String collection;
  final Record? item;
  final List<Record> cards;
  final String reference;
  final FinanceStatement? bill;
  final Record? defaults;
  final List<String> ownNames;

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
  late bool _ownTransfer;
  bool _ownTransferChanged = false;
  late String _accountGroup;
  late String _investmentKind;
  String? _error;

  String _defaultDate() {
    final now = iso(DateTime.now());
    return monthOf(now) == widget.reference ? now : '${widget.reference}-01';
  }

  @override
  void initState() {
    super.initState();
    final item = widget.item ?? widget.defaults ?? {};
    _kind = item['kind'] as String? ?? 'expense';
    final group = investmentGroupOf(Map<String, dynamic>.from(item));
    _accountGroup = group == 'reserve'
        ? 'reserve'
        : group == 'portfolio'
        ? 'excluded'
        : 'general';
    _investmentKind =
        item['investmentKind'] as String? ??
        (_kind == 'expense' ? 'contribution' : 'other');
    _status = item['status'] as String? ?? 'settled';
    _recurring = item['recurring'] == true;
    _ownTransfer = isOwnTransfer(
      Map<String, dynamic>.from(item),
      names: widget.ownNames,
    );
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
    final item = widget.item ?? widget.defaults ?? {};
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
            'limitUnknown': false,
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
            if (_ownTransferChanged || item.containsKey('ownTransfer'))
              'ownTransfer': _ownTransfer,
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
            'accountGroup': _accountGroup == 'general'
                ? 'general'
                : 'investment',
            'investmentClassification': 'manual',
            if (_accountGroup != 'general') 'investmentKind': _investmentKind,
            if (_accountGroup != 'general')
              'investmentGroup': _accountGroup == 'reserve'
                  ? 'reserve'
                  : 'portfolio',
            'method': _value('method'),
            'party': _kind == 'income' ? _value('party') : '',
            'category': _kind == 'expense'
                ? (category.isEmpty
                      ? categorize(description) ?? 'Outros'
                      : category)
                : '',
            'status': _status,
            'recurring': _recurring,
            if (_ownTransferChanged || item.containsKey('ownTransfer'))
              'ownTransfer': _ownTransfer,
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
              if (collection == 'entries') ...[
                _dropdown('Área', _accountGroup, [
                  ('general', 'Contas gerais'),
                  ('reserve', 'Reserva de emergência'),
                  if (_accountGroup == 'excluded')
                    ('excluded', 'Fora do orçamento (registro antigo)'),
                ], (value) => _accountGroup = value),
                if (_accountGroup == 'reserve')
                  _dropdown(
                    'Tipo do movimento',
                    _investmentKind,
                    [
                      ('contribution', 'Aporte'),
                      ('redemption', 'Resgate'),
                      ('yield', 'Rendimento'),
                      ('other', 'Outro / revisar'),
                    ],
                    (value) {
                      _investmentKind = value;
                      if (value == 'contribution') _kind = 'expense';
                      if (value == 'redemption' || value == 'yield') {
                        _kind = 'income';
                      }
                    },
                  ),
              ],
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
                icon: const NeoIcon(NeoSymbol.calendar),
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
              if (collection == 'entries' || collection == 'purchases')
                SwitchListTile(
                  title: const Text('Transferência entre minhas contas'),
                  subtitle: Text(
                    collection == 'purchases'
                        ? 'Principal fora dos gastos; dívida integral mantida na fatura. Encargos identificados continuam como despesa.'
                        : 'Fora de ganhos, gastos e gráficos. O registro permanece no histórico.',
                  ),
                  value: _ownTransfer,
                  onChanged: (value) => setState(() {
                    _ownTransfer = value;
                    _ownTransferChanged = true;
                  }),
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
                    'Registre compras e pagamentos de fatura em Gastos → Cartão.',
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
