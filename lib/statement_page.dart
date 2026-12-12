import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'statement_import.dart';
import 'design_system.dart';
import 'app_preferences.dart';
import 'statement_pdf_reader.dart';
import 'mercado_pago_invoice.dart';
import 'nubank_invoice.dart';
import 'statement_reader.dart';
import 'statement_document.dart';
import 'finance.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';

List<StatementRow> _parseStatement((Uint8List, String) input) =>
    readStatement(input.$1, input.$2);

List<StatementRow> _parsePdfStatement((String, String) input) =>
    readPdfStatement(input.$1, input.$2);

class StatementPage extends StatefulWidget {
  const StatementPage({
    super.key,
    required this.ledger,
    required this.referenceMonth,
    required this.onSave,
  });

  final Map<String, dynamic> ledger;
  final String referenceMonth;
  final Future<void> Function(Map<String, dynamic>) onSave;

  @override
  State<StatementPage> createState() => _StatementPageState();
}

class _StatementPageState extends State<StatementPage> {
  static const _picker = MethodChannel('gastos/documentos');
  final _date = DateFormat('yyyy-MM-dd');
  final _day = DateFormat('dd/MM/yyyy');
  final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: r'R$');
  List<StatementRow>? _rows;
  String? _fileName;
  DateTimeRange? _fileRange;
  DateTimeRange? _range;
  bool? _cardStatement;
  bool _positiveCharges = false;
  bool _busy = false;
  String? _cardId;
  String? _billMonth;
  String? _error;
  String? _invoiceNotice;
  StatementDocumentKind _documentKind = StatementDocumentKind.unknown;
  final Set<String> _excluded = {};

  void _changeOptions(VoidCallback change) {
    setState(() {
      change();
      _excluded.clear();
      _error = null;
    });
  }

  Future<void> _readFile() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await _picker.invokeMapMethod<String, dynamic>(
        'openStatement',
      );
      if (file == null || !mounted) return;
      final name = file['name'];
      final bytes = file['bytes'];
      final pdfText = file['pdfText'];
      if (name is! String) {
        throw const FormatException('O seletor devolveu um arquivo inválido.');
      }
      final extension = name.toLowerCase();
      final kind = identifyStatementDocument(
        pdfText is String
            ? pdfText
            : bytes is Uint8List
            ? utf8.decode(bytes, allowMalformed: true)
            : '',
      );
      final rows = switch ((extension.endsWith('.pdf'), pdfText, bytes)) {
        (true, final String text, _) => await compute(_parsePdfStatement, (
          text,
          name,
        )),
        (false, _, final Uint8List content) => await compute(_parseStatement, (
          content,
          name,
        )),
        _ => throw const FormatException(
          'O seletor devolveu um arquivo inválido.',
        ),
      };
      if (rows.isEmpty) {
        throw const FormatException(
          'Nenhuma movimentação foi encontrada no arquivo.',
        );
      }
      final hasCard = rows.any((row) => row.isCreditCard);
      if (hasCard && rows.any((row) => !row.isCreditCard)) {
        throw const FormatException(
          'O arquivo reúne movimentações de conta e cartão. Exporte os extratos separadamente.',
        );
      }
      final dates = rows.map((row) => row.date).toList()..sort();
      final invoiceDueMonth = extension.endsWith('.pdf') && pdfText is String
          ? mercadoPagoInvoiceDueMonth(pdfText) ??
                nubankInvoiceDueMonth(pdfText)
          : null;
      final nubank = pdfText is String && isNubankInvoice(pdfText);
      final rounding = nubank
          ? nubankInvoiceRoundingDifference(pdfText, rows)
          : 0;
      final range = DateTimeRange(
        start: DateTime.parse(dates.first),
        end: DateTime.parse(dates.last),
      );
      if (!mounted) return;
      _changeOptions(() {
        _fileName = name;
        _rows = rows;
        _fileRange = range;
        _range = range;
        _documentKind = kind;
        _invoiceNotice = nubank
            ? '${rounding != 0 ? 'O PDF tem uma diferença de arredondamento de ${rounding.abs()} centavo(s) entre as linhas e o resumo. Mantivemos cada valor impresso. ' : ''}Saldo anterior e pagamentos não são novas compras. Registre a baixa da fatura em Gastos → Cartão.'
            : null;
        _cardStatement = extension.endsWith('.ofx')
            ? hasCard
            : switch (kind) {
                StatementDocumentKind.account => false,
                StatementDocumentKind.invoice => true,
                _ => null,
              };
        _billMonth = invoiceDueMonth ?? dates.last.substring(0, 7);
        _positiveCharges =
            invoiceDueMonth != null ||
            extension.endsWith('.csv') ||
            kind == StatementDocumentKind.invoice &&
                rows.where((row) => row.cents > 0).length >
                    rows.where((row) => row.cents < 0).length;
      });
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message ?? 'O arquivo não pôde ser aberto.',
        );
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Não foi possível interpretar o extrato.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createCard() async {
    final form = GlobalKey<FormState>();
    var name = "";
    var limit = "";
    var closing = "";
    var due = "";
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Cadastrar cartão'),
          content: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Dê um nome ao cartão. Não precisamos do número, senha ou código de segurança.',
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    onChanged: (v) => name = v,
                    decoration: const InputDecoration(
                      labelText: 'Nome do cartão',
                    ),
                    maxLength: 60,
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Informe o nome.'
                        : null,
                  ),
                  TextFormField(
                    onChanged: (v) => limit = v,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Limite (opcional)',
                    ),
                    validator: (v) =>
                        v!.trim().isEmpty ||
                            (parseMoney(v) != null && parseMoney(v)! >= 0)
                        ? null
                        : 'Informe um valor válido.',
                  ),
                  for (final field in [
                    ('Fechamento (dia, opcional)', (String v) => closing = v),
                    ('Vencimento (dia, opcional)', (String v) => due = v),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TextFormField(
                        onChanged: field.$2,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: field.$1),
                        validator: (v) =>
                            v!.trim().isEmpty ||
                                ((int.tryParse(v) ?? 0) >= 1 &&
                                    (int.tryParse(v) ?? 32) <= 31)
                            ? null
                            : 'Use um dia de 1 a 31.',
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(dialog, true);
              },
              child: const Text('Salvar cartão'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      setState(() => _busy = true);
      final next =
          jsonDecode(jsonEncode(widget.ledger)) as Map<String, dynamic>;
      final id =
          'card-${sha256.convert(utf8.encode('${DateTime.now().microsecondsSinceEpoch}|$name'))}';
      (next['cards'] as List).add({
        'id': id,
        'name': name.trim(),
        'limit': parseMoney(limit) ?? 0,
        'limitUnknown': limit.trim().isEmpty,
        'closingDay': int.tryParse(closing),
        'dueDay': int.tryParse(due),
      });
      await widget.onSave(next);
      if (mounted) _changeOptions(() => _cardId = id);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Não foi possível salvar o cartão. Os registros anteriores foram preservados.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _configureOwnTransfers() async {
    var input = (widget.ledger['ownTransferNames'] as List? ?? [])
        .whereType<String>()
        .join('\n');
    String? validation;
    final names = await showDialog<List<String>>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Transferências próprias'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Usamos sempre seu nome completo do Perfil para identificar transferências entre suas contas. Se o banco usar outra grafia, informe nomes adicionais abaixo. Registros antigos permanecem no histórico, fora de ganhos e gastos. No cartão, a dívida e os encargos continuam na fatura. Não inclua nomes de outras pessoas.',
                ),
                const SizedBox(height: 12),
                Text(
                  'Nome do perfil: ${widget.ledger['_profileName'] ?? AppPreferences.instance.name}',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: input,
                  onChanged: (value) => input = value,
                  autocorrect: false,
                  enableSuggestions: false,
                  minLines: 2,
                  maxLines: 5,
                  decoration: InputDecoration(
                    labelText: 'Nomes adicionais, um por linha (opcional)',
                    errorText: validation,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                try {
                  Navigator.pop(dialog, validateOwnTransferNames(input));
                } on FormatException catch (e) {
                  update(() => validation = e.message);
                }
              },
              child: const Text('Salvar nomes'),
            ),
          ],
        ),
      ),
    );
    if (names == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.onSave({...widget.ledger, 'ownTransferNames': names});
      if (mounted) _changeOptions(() {});
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Não foi possível salvar os nomes. Seus dados foram preservados.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickRange() async {
    final available = _fileRange!;
    final selection = await showDateRangePicker(
      context: context,
      firstDate: available.start,
      lastDate: available.end,
      initialDateRange: _range,
      helpText: 'Período para importar',
    );
    if (selection != null && mounted) _changeOptions(() => _range = selection);
  }

  Future<void> _confirm(StatementImportPlan plan, Set<String> selected) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(plan.apply(selected));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${selected.length} lançamento(s) importado(s).'),
        ),
      );
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Não foi possível salvar. Os registros atuais foram preservados.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final range = _range;
    final cards = (widget.ledger['cards'] as List).cast<Map<String, dynamic>>();
    final cardId = cards.any((card) => card['id'] == _cardId) ? _cardId : null;
    final months = {
      ?_billMonth,
      widget.referenceMonth,
      for (final row in rows ?? const <StatementRow>[])
        row.date.substring(0, 7),
      if (range != null)
        DateFormat(
          'yyyy-MM',
        ).format(DateTime(range.end.year, range.end.month + 1)),
    }.toList()..sort();
    StatementImportPlan? plan;
    String? optionError;
    final accountAsInvoice =
        _cardStatement == true &&
        _documentKind == StatementDocumentKind.account;
    if (!accountAsInvoice &&
        rows != null &&
        range != null &&
        (_cardStatement == false ||
            _cardStatement == true && cardId != null && _billMonth != null)) {
      try {
        plan = planStatementImport(
          rows,
          widget.ledger,
          from: _date.format(range.start),
          to: _date.format(range.end),
          cardId: _cardStatement == true ? cardId : null,
          billMonth: _cardStatement == true ? _billMonth : null,
          positiveCardCharges: _positiveCharges,
          sourceName: _fileName,
        );
      } on FormatException catch (error) {
        optionError = error.message;
      }
    }
    final selected = {
      for (final item in plan?.items ?? const <StatementImportItem>[])
        if (item.selectable && !_excluded.contains(item.id)) item.id,
    };
    final activePlan = plan;
    final message = _error ?? optionError;

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Importe o extrato final do Nubank, Inter ou Mercado Pago em PDF com texto, OFX ou CSV. Confira a prévia antes de salvar.',
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _configureOwnTransfers,
                          icon: const NeoIcon(NeoSymbol.activity),
                          label: const Text('Transferências próprias'),
                        ),
                        if (_invoiceNotice != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(_invoiceNotice!),
                          ),
                        FilledButton.tonalIcon(
                          onPressed: _busy ? null : _readFile,
                          icon: const NeoIcon(NeoSymbol.upload),
                          label: Text(
                            rows == null
                                ? 'Escolher extrato'
                                : 'Trocar arquivo',
                          ),
                        ),
                        if (_fileName case final name?)
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (accountAsInvoice)
                          const Padding(
                            padding: EdgeInsets.only(top: 12),
                            child: Text(
                              'Este arquivo é um extrato da conta. Ele mostra pagamentos de fatura, mas não as compras do cartão. Escolha Conta bancária ou envie a fatura detalhada do cartão.',
                            ),
                          ),
                        if (range != null) ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed:
                                _busy || _fileRange?.duration == Duration.zero
                                ? null
                                : _pickRange,
                            icon: const NeoIcon(NeoSymbol.calendar),
                            label: Text(
                              '${_day.format(range.start)} a ${_day.format(range.end)}',
                            ),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<bool>(
                            key: ValueKey(_cardStatement),
                            initialValue: _cardStatement,
                            decoration: const InputDecoration(
                              labelText: 'Tipo de extrato',
                              border: OutlineInputBorder(),
                            ),
                            hint: const Text('Escolha conta ou fatura'),
                            items: const [
                              DropdownMenuItem(
                                value: false,
                                child: Text('Conta bancária'),
                              ),
                              DropdownMenuItem(
                                value: true,
                                child: Text('Fatura de cartão'),
                              ),
                            ],
                            onChanged: _busy
                                ? null
                                : (value) {
                                    if (value != null) {
                                      _changeOptions(
                                        () => _cardStatement = value,
                                      );
                                    }
                                  },
                          ),
                          if (_cardStatement == true) ...[
                            const SizedBox(height: 12),
                            if (cards.isEmpty)
                              const Text(
                                'Cadastre o cartão aqui para continuar a prévia da fatura.',
                              ),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _createCard,
                              icon: const NeoIcon(NeoSymbol.add),
                              label: Text(
                                cards.isEmpty
                                    ? 'Cadastrar cartão e continuar'
                                    : 'Cadastrar outro cartão',
                              ),
                            ),
                            if (cards.isNotEmpty)
                              DropdownButtonFormField<String>(
                                initialValue: cardId,
                                decoration: const InputDecoration(
                                  labelText: 'Cartão cadastrado',
                                  border: OutlineInputBorder(),
                                ),
                                isExpanded: true,
                                items: [
                                  for (final card in cards)
                                    DropdownMenuItem(
                                      value: card['id'] as String,
                                      child: Text(
                                        card['name'] as String,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                                onChanged: _busy
                                    ? null
                                    : (id) =>
                                          _changeOptions(() => _cardId = id),
                              ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<String>(
                              key: ValueKey(_billMonth),
                              initialValue: _billMonth,
                              decoration: const InputDecoration(
                                labelText: 'Mês de vencimento da fatura',
                                border: OutlineInputBorder(),
                              ),
                              items: [
                                for (final month in months)
                                  DropdownMenuItem(
                                    value: month,
                                    child: Text(
                                      DateFormat.yMMMM(
                                        'pt_BR',
                                      ).format(DateTime.parse('$month-01')),
                                    ),
                                  ),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (month) => _changeOptions(
                                      () => _billMonth = month,
                                    ),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Compras aparecem como valores positivos',
                              ),
                              subtitle: const Text(
                                'Confira o sinal de uma compra no arquivo antes de confirmar.',
                              ),
                              value: _positiveCharges,
                              onChanged: _busy
                                  ? null
                                  : (value) => _changeOptions(
                                      () => _positiveCharges = value,
                                    ),
                            ),
                          ],
                        ],
                        if (message != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(message),
                            ),
                          ),
                        if (plan != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            '${selected.length} selecionado(s) · ${plan.items.where((item) => !item.selectable).length} fora da importação',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (plan.outsidePeriod > 0)
                            Text(
                              '${plan.outsidePeriod} movimentação(ões) fora do período selecionado.',
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (plan != null)
                  SliverList.builder(
                    itemCount: plan.items.length,
                    itemBuilder: (context, index) {
                      final item = plan!.items[index];
                      final value = AppPreferences.instance.hideAmounts
                          ? 'R\$ ••••'
                          : _currency.format(item.cents.abs() / 100);
                      final title = '${item.description} · $value';
                      final detail = [
                        _day.format(DateTime.parse(item.date)),
                        switch (item.kind) {
                          'income' => 'Entrada',
                          'expense' => 'Saída',
                          'purchase' => 'Compra na fatura',
                          'duplicate' => 'Possível duplicata',
                          _ => 'Revisar',
                        },
                        item.note,
                      ].where((part) => part.isNotEmpty).join(' · ');
                      return item.selectable
                          ? CheckboxListTile(
                              controlAffinity: ListTileControlAffinity.leading,
                              value: selected.contains(item.id),
                              title: Text(title),
                              subtitle: Text(detail),
                              onChanged: _busy
                                  ? null
                                  : (checked) => setState(() {
                                      if (checked == true) {
                                        _excluded.remove(item.id);
                                      } else {
                                        _excluded.add(item.id);
                                      }
                                    }),
                            )
                          : ListTile(
                              leading: const NeoIcon(NeoSymbol.shield),
                              title: Text(title),
                              subtitle: Text(detail),
                            );
                    },
                  ),
              ],
            ),
          ),
          if (activePlan != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                onPressed: _busy || selected.isEmpty
                    ? null
                    : () => _confirm(activePlan, selected),
                child: const Text('Confirmar importação'),
              ),
            ),
        ],
      ),
    );
  }
}
