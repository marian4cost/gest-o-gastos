import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'design_system.dart';
import 'brokerage_notes.dart';
import 'finance.dart' show movements, parseMoney;
import 'investment_movements.dart';
import 'investment_portfolio.dart';

String _money(int? value, bool hidden) => hidden
    ? r'R$ ••••'
    : value == null
    ? 'Não informado'
    : NumberFormat.currency(locale: 'pt_BR', symbol: r'R$').format(value / 100);
String _date(String value) => validInvestmentDate(value)
    ? '${value.substring(8, 10)}/${value.substring(5, 7)}/${value.substring(0, 4)}'
    : value;

/// Embeddable in the Gastos scroll view. This widget does not own a Scaffold.
class InvestmentsPage extends StatefulWidget {
  const InvestmentsPage({
    super.key,
    required this.ledger,
    required this.hideAmounts,
    required this.onSave,
    this.referenceMonth,
    this.onAddMovement,
    this.onEditMovement,
  });
  final Map<String, dynamic> ledger;
  final bool hideAmounts;
  final Future<void> Function(Map<String, dynamic>) onSave;
  final String? referenceMonth;
  final void Function(String group)? onAddMovement;
  final void Function(Map<String, dynamic> entry)? onEditMovement;

  @override
  State<InvestmentsPage> createState() => _InvestmentsPageState();
}

class _InvestmentsPageState extends State<InvestmentsPage> {
  static const _capture = MethodChannel('gastos/investments');
  String _section = 'portfolio';
  bool _busy = false;
  String? _error;

  Future<void> _review(List<InvestmentDraft> drafts) async {
    final result = await Navigator.of(context).push<InvestmentReviewResult>(
      MaterialPageRoute(
        builder: (_) => InvestmentReviewPage(
          drafts: drafts,
          hideAmounts: widget.hideAmounts,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final updated = saveInvestmentSnapshots(
        widget.ledger,
        result.drafts,
        reviewed: true,
        acceptInconsistencies: result.acceptInconsistencies,
      );
      final before = investmentRecords(
        widget.ledger,
        'investmentSnapshots',
      ).length;
      final added =
          investmentRecords(updated, 'investmentSnapshots').length - before;
      await widget.onSave(updated);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              added == 0
                  ? 'Essas posições já estavam salvas.'
                  : '$added posição(ões) salva(s). Histórico preservado.',
            ),
          ),
        );
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Não foi possível salvar. Tente novamente.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    List<InvestmentDraft>? drafts;
    try {
      final images = await _capture.invokeListMethod<dynamic>('pickImages');
      if (!mounted || images == null || images.isEmpty) return;
      drafts = [];
      for (final image in images) {
        if (image is! Map) continue;
        final parsed = parseInvestmentCapture(
          '${image['text'] ?? ''}',
          capturedAt: investmentDate(DateTime.now()),
        );
        drafts.addAll(
          parsed.isEmpty
              ? [
                  _emptyDraft(
                    notes: [
                      if (image['error'] is String)
                        image['error'] as String
                      else
                        'Não foi possível reconhecer um ativo nesta imagem. Preencha manualmente.',
                    ],
                  ),
                ]
              : parsed,
        );
      }
      if (drafts.isEmpty) drafts.add(_emptyDraft());
    } on MissingPluginException {
      if (mounted) {
        setState(
          () => _error =
              'Leitura de imagens disponível no Android. Use a entrada manual.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message ?? 'Não foi possível ler as imagens.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _error = 'Não foi possível ler as imagens. Use a entrada manual.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (drafts != null && mounted) await _review(drafts);
  }

  InvestmentDraft _emptyDraft({List<String> notes = const []}) =>
      InvestmentDraft(
        ticker: '',
        institution: '',
        capturedAt: investmentDate(DateTime.now()),
        notes: notes,
      );

  void _details(Map<String, dynamic> position) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _PositionHistoryPage(
          ledger: widget.ledger,
          position: position,
          hideAmounts: widget.hideAmounts,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final positions = currentInvestmentPositions(
      widget.ledger,
      throughMonth: widget.referenceMonth,
    );
    final known = positions
        .where((p) => p['currentValueCents'] is int)
        .toList();
    final subtotal = known.fold<int>(
      0,
      (sum, p) => sum + (p['currentValueCents'] as int),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Carteira'),
              selected: _section == 'portfolio',
              onSelected: (_) => setState(() => _section = 'portfolio'),
            ),
            ChoiceChip(
              label: const Text('Reservas'),
              selected: _section == 'reserve',
              onSelected: (_) => setState(() => _section = 'reserve'),
            ),
            ChoiceChip(
              label: const Text('Notas'),
              selected: _section == 'notes',
              onSelected: (_) => setState(() => _section = 'notes'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_section == 'reserve')
          _reserveView()
        else if (_section == 'notes')
          _notesView()
        else ...[
          NeoSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Subtotal dos ativos cadastrados'),
                const SizedBox(height: 8),
                Text(
                  _money(known.isEmpty ? null : subtotal, widget.hideAmounts),
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  '${positions.length} posição(ões) • ${known.length} com valor atual informado',
                ),
                const SizedBox(height: 8),
                Text(
                  widget.referenceMonth == null
                      ? 'Última posição de cada ativo. Um print parcial não representa a carteira inteira.'
                      : 'Última posição conhecida até ${widget.referenceMonth}. Um print parcial não representa a carteira inteira.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _import,
                icon: const NeoIcon(NeoSymbol.photo),
                label: const Text('Importar prints'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _review([_emptyDraft()]),
                icon: const NeoIcon(NeoSymbol.add),
                label: const Text('Adicionar posição'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'OCR no aparelho. As imagens originais não são salvas pelo app. Confira os dados antes de confirmar.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 20),
          if (positions.isEmpty)
            const NeoSurface(
              child: Text(
                'Sua carteira começa na primeira posição cadastrada. Adicione um print ou preencha os dados de um ativo.',
              ),
            )
          else
            NeoSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Valor por ativo',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  const Text('Toque em uma barra para abrir o histórico.'),
                  const SizedBox(height: 12),
                  InvestmentBars(
                    positions: positions,
                    hideAmounts: widget.hideAmounts,
                    onSelected: _details,
                  ),
                ],
              ),
            ),
          const SizedBox(height: 20),
          _movementList('portfolio'),
        ],
      ],
    );
  }

  Future<void> _importNotes() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    List<BrokerageNoteDraft>? drafts;
    try {
      final images = await _capture.invokeListMethod<dynamic>('pickImages');
      if (!mounted || images == null || images.isEmpty) return;
      drafts = [];
      for (final image in images.whereType<Map>()) {
        List<BrokerageNoteDraft> parsed;
        try {
          parsed = readBrokerageNotes(
            '${image['text'] ?? ''}',
            institution: '',
          );
        } on FormatException {
          parsed = [];
        }
        drafts.addAll(
          parsed.isEmpty
              ? [
                  BrokerageNoteDraft(
                    partial: true,
                    notes: [
                      image['error'] is String
                          ? image['error'] as String
                          : 'Leitura incompleta. Preencha os campos disponíveis.',
                    ],
                  ),
                ]
              : parsed.map(
                  (draft) => image['error'] is String
                      ? draft.copyWith(
                          notes: [...draft.notes, image['error'] as String],
                        )
                      : draft,
                ),
        );
      }
    } on MissingPluginException {
      if (mounted) {
        setState(
          () => _error =
              'Leitura de imagens disponível no Android. Use a entrada manual.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message ?? 'Não foi possível ler as notas.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Não foi possível ler as notas. Use a entrada manual.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (drafts != null && drafts.isNotEmpty && mounted) {
      await _reviewNotes(drafts);
    }
  }

  Future<void> _reviewNotes(List<BrokerageNoteDraft> drafts) async {
    final reviewed = await Navigator.of(context).push<List<BrokerageNoteDraft>>(
      MaterialPageRoute(
        builder: (_) =>
            _NotesReviewPage(drafts: drafts, hideAmounts: widget.hideAmounts),
      ),
    );
    if (reviewed == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final next = saveBrokerageNotes(widget.ledger, reviewed, reviewed: true);
      final added =
          investmentRecords(next, 'investmentNotes').length -
          investmentRecords(widget.ledger, 'investmentNotes').length;
      await widget.onSave(next);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              added == 0
                  ? 'Essas notas já estavam salvas.'
                  : '$added nota(s) salva(s).',
            ),
          ),
        );
      }
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Não foi possível salvar as notas. Tente novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _notesView() {
    final notes =
        investmentRecords(widget.ledger, 'investmentNotes')
            .where(
              (n) =>
                  widget.referenceMonth == null ||
                  n['operationDate'] == null ||
                  '${n['operationDate']}'.startsWith(widget.referenceMonth!),
            )
            .toList()
          ..sort(
            (a, b) => '${b['operationDate'] ?? ''}'.compareTo(
              '${a['operationDate'] ?? ''}',
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NeoSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Notas de corretagem',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'Guarde os resumos como evidências separadas da carteira. O líquido da nota não é o valor investido em cada ativo.',
              ),
              const SizedBox(height: 8),
              const Text(
                'Para quantidades, preços e custos, abra Detalhes no banco ou consulte a nota completa. Cadastre a posição na aba Carteira.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _importNotes,
              icon: const NeoIcon(NeoSymbol.photo),
              label: const Text('Importar notas (prints)'),
            ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () =>
                        _reviewNotes([const BrokerageNoteDraft(partial: true)]),
              icon: const NeoIcon(NeoSymbol.add),
              label: const Text('Adicionar resumo'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'OCR no aparelho. Imagens originais não são salvas pelo app.',
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 16),
        if (notes.isEmpty)
          const Text('Nenhuma nota registrada neste período.')
        else
          for (final note in notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _BrokerageNoteCard(
                note: note,
                hideAmounts: widget.hideAmounts,
              ),
            ),
      ],
    );
  }

  String get _movementMonth =>
      widget.referenceMonth ?? investmentDate(DateTime.now()).substring(0, 7);

  List<Map<String, dynamic>> _movements(String group, {bool history = false}) {
    final result = <Map<String, dynamic>>[];
    for (final entry in investmentRecords(widget.ledger, 'entries')) {
      final months = <String>{_movementMonth};
      if (history) {
        // Later recurring occurrences default to pending. Only the source month
        // and explicitly overridden months can affect the effective balance.
        // Visiting these sparse months preserves the entire history without an
        // unbounded loop from the oldest source date to the selected month.
        final date = '${entry['date']}';
        if (validInvestmentDate(date)) months.add(date.substring(0, 7));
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

  Widget _movementList(String group) {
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
        if (widget.onAddMovement != null)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => widget.onAddMovement!(group),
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
                onTap: widget.onEditMovement == null
                    ? null
                    : () => widget.onEditMovement!(
                        investmentRecords(widget.ledger, 'entries').firstWhere(
                          (source) => source['id'] == entry['sourceId'],
                        ),
                      ),
                leading: NeoIcon(
                  group == 'reserve' ? NeoSymbol.wallet : NeoSymbol.investment,
                ),
                title: Text('${entry['description'] ?? 'Investimento'}'),
                subtitle: Text(
                  '${_date('${entry['date']}')} • ${switch (entry['investmentKind']) {
                    'contribution' => 'Aporte',
                    'redemption' => 'Resgate',
                    'yield' => 'Rendimento',
                    _ => 'Tipo não definido',
                  }}${entry['status'] == 'settled' ? '' : ' • Pendente'}',
                ),
                trailing: Text(
                  _money(entry['amount'] as int?, widget.hideAmounts),
                ),
              ),
            ),
      ],
    );
  }

  Widget _reserveView() {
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
      if (widget.referenceMonth == null ||
          month.compareTo(widget.referenceMonth!) <= 0) {
        balance += delta;
      }
      if (widget.referenceMonth != null &&
          month.compareTo(widget.referenceMonth!) < 0) {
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
              Text('Reservas', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              const Text('Variação identificada nos movimentos'),
              Text(
                _money(balance, widget.hideAmounts),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                'Aportes + rendimentos − resgates pagos ou recebidos. Não inclui pendências nem saldos sem lançamento.',
              ),
              if (widget.referenceMonth != null)
                Text(
                  'Variação anterior registrada: ${_money(balanceBefore, widget.hideAmounts)}',
                ),
              if (unclassified > 0)
                Text(
                  '$unclassified movimento(s) com tipo não definido fora do saldo. Toque para revisar.',
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _movementList('reserve'),
      ],
    );
  }
}

class InvestmentBars extends StatelessWidget {
  const InvestmentBars({
    super.key,
    required this.positions,
    required this.hideAmounts,
    required this.onSelected,
  });
  final List<Map<String, dynamic>> positions;
  final bool hideAmounts;
  final ValueChanged<Map<String, dynamic>> onSelected;

  @override
  Widget build(BuildContext context) {
    final maximum = positions.fold<int>(
      1,
      (m, p) => math.max(m, p['currentValueCents'] as int? ?? 0),
    );
    return Column(
      children: [
        for (final position in positions)
          Semantics(
            label:
                '${position['ticker']}, ${position['institution']}, ${_money(position['currentValueCents'] as int?, hideAmounts)}. Abrir histórico.',
            button: true,
            child: ExcludeSemantics(
              child: InkWell(
                key: ValueKey('investment-bar-${position['positionId']}'),
                onTap: () => onSelected(position),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 8,
                        children: [
                          Text(
                            '${position['ticker']} • ${position['institution']}',
                          ),
                          Text(
                            _money(
                              position['currentValueCents'] as int?,
                              hideAmounts,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 22,
                        child: CustomPaint(
                          painter: _InvestmentBarPainter(
                            fraction: hideAmounts
                                ? .6
                                : ((position['currentValueCents'] as int? ??
                                          0) /
                                      maximum),
                            color: Theme.of(context).colorScheme.primary,
                            background: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .09),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Posição de ${_date('${position['capturedAt']}')}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _InvestmentBarPainter extends CustomPainter {
  const _InvestmentBarPainter({
    required this.fraction,
    required this.color,
    required this.background,
  });
  final double fraction;
  final Color color;
  final Color background;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
      Paint()..color = background,
    );
    final width = size.width * fraction.clamp(0, 1);
    if (width > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, width, size.height),
          const Radius.circular(8),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_InvestmentBarPainter oldDelegate) =>
      fraction != oldDelegate.fraction ||
      color != oldDelegate.color ||
      background != oldDelegate.background;
}

class _PositionHistoryPage extends StatelessWidget {
  const _PositionHistoryPage({
    required this.ledger,
    required this.position,
    required this.hideAmounts,
  });
  final Map<String, dynamic> ledger;
  final Map<String, dynamic> position;
  final bool hideAmounts;
  @override
  Widget build(BuildContext context) {
    final history = investmentHistory(ledger, '${position['positionId']}');
    final canonical = '${position['ticker']}'.replaceFirst(RegExp(r'F$'), '');
    final relatedNotes = investmentRecords(ledger, 'investmentNotes')
        .where(
          (note) =>
              (note['papers'] as List? ?? const []).whereType<String>().any(
                (paper) => paper.replaceFirst(RegExp(r'F$'), '') == canonical,
              ),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text('${position['ticker']} • Histórico')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            '${position['institution']}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'Desde a primeira evidência em ${_date('${history.first['capturedAt']}')}. As posições não representam compras ou movimentações.',
          ),
          const SizedBox(height: 16),
          if (relatedNotes.isNotEmpty) ...[
            Text(
              'Notas relacionadas',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Resumos associados pelo código do papel; não alteram esta posição.',
            ),
            const SizedBox(height: 12),
            for (final note in relatedNotes)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _BrokerageNoteCard(note: note, hideAmounts: hideAmounts),
              ),
            Text(
              'Posições registradas',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
          ],
          for (final snapshot in history.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: NeoSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _date('${snapshot['capturedAt']}'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    _SnapshotFields(
                      snapshot: snapshot,
                      hideAmounts: hideAmounts,
                    ),
                    if (snapshot['reviewedInconsistencies'] == true)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('Salva com divergências revisadas.'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SnapshotFields extends StatelessWidget {
  const _SnapshotFields({required this.snapshot, required this.hideAmounts});
  final Map<String, dynamic> snapshot;
  final bool hideAmounts;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (label, field) in [
        ('Quantidade', 'quantityMicros'),
        ('Preço médio', 'averagePriceCents'),
        ('Custo', 'costCents'),
        ('Valor atual', 'currentValueCents'),
        ('Cotação', 'quoteCents'),
        ('Resultado informado', 'resultCents'),
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              Flexible(
                child: Text(
                  field == 'quantityMicros'
                      ? hideAmounts
                            ? '••••'
                            : snapshot[field] is int
                            ? investmentQuantityLabel(snapshot[field] as int)
                            : 'Não informado'
                      : _money(snapshot[field] as int?, hideAmounts),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

class InvestmentReviewResult {
  const InvestmentReviewResult(this.drafts, this.acceptInconsistencies);
  final List<InvestmentDraft> drafts;
  final bool acceptInconsistencies;
}

class InvestmentReviewPage extends StatefulWidget {
  const InvestmentReviewPage({
    super.key,
    required this.drafts,
    this.hideAmounts = false,
  });
  final List<InvestmentDraft> drafts;
  final bool hideAmounts;
  @override
  State<InvestmentReviewPage> createState() => _InvestmentReviewPageState();
}

class _InvestmentReviewPageState extends State<InvestmentReviewPage> {
  late List<InvestmentDraft> _drafts;
  late bool _hidden;
  bool _reviewed = false;
  bool _accept = false;
  late final TextEditingController _institution;
  @override
  void initState() {
    super.initState();
    _drafts = [...widget.drafts];
    _hidden = widget.hideAmounts;
    _institution = TextEditingController();
  }

  @override
  void dispose() {
    _institution.dispose();
    super.dispose();
  }

  Future<void> _edit(int index) async {
    final draft = await Navigator.of(context).push<InvestmentDraft>(
      MaterialPageRoute(
        builder: (_) =>
            _PositionEditor(draft: _drafts[index], hideAmounts: _hidden),
      ),
    );
    if (draft != null && mounted) {
      setState(() {
        _drafts[index] = draft;
        _reviewed = false;
        _accept = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasErrors = _drafts.any((d) => d.errors.isNotEmpty);
    final hasWarnings = _drafts.any((d) => d.inconsistencies.isNotEmpty);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Revisar posições'),
        actions: [
          IconButton(
            tooltip: _hidden
                ? 'Mostrar valores para revisar'
                : 'Ocultar valores',
            onPressed: () => setState(() => _hidden = !_hidden),
            icon: NeoIcon(_hidden ? NeoSymbol.eyeOff : NeoSymbol.eye),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Confira com os prints. Campos sem leitura ficam em branco. Totais da carteira não são distribuídos entre os ativos.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _institution,
            decoration: const InputDecoration(
              labelText: 'Instituição para todas as posições',
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              _drafts = _drafts
                  .map((d) => d.withIdentity(institution: _institution.text))
                  .toList();
              _reviewed = false;
              _accept = false;
            }),
            child: const Text('Aplicar instituição a todas'),
          ),
          for (var i = 0; i < _drafts.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: NeoSurface(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _drafts[i].ticker.isEmpty
                                ? 'Ativo não identificado'
                                : _drafts[i].ticker,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Editar posição ${i + 1}',
                          onPressed: () => _edit(i),
                          icon: const NeoIcon(NeoSymbol.edit),
                        ),
                        IconButton(
                          tooltip: 'Excluir da prévia',
                          onPressed: () => setState(() {
                            _drafts.removeAt(i);
                            _reviewed = false;
                            _accept = false;
                          }),
                          icon: const NeoIcon(NeoSymbol.trash),
                        ),
                      ],
                    ),
                    Text(
                      '${_drafts[i].institution.isEmpty ? 'Instituição não informada' : _drafts[i].institution} • ${_date(_drafts[i].capturedAt)}',
                    ),
                    _SnapshotFields(
                      snapshot: _drafts[i].values,
                      hideAmounts: _hidden,
                    ),
                    for (final note in _drafts[i].notes)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          note,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    for (final issue in [
                      ..._drafts[i].errors,
                      ..._drafts[i].inconsistencies,
                    ])
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          issue,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                    TextButton(
                      onPressed: () => _edit(i),
                      child: const Text('Editar dados e data'),
                    ),
                  ],
                ),
              ),
            ),
          if (hasWarnings)
            CheckboxListTile(
              value: _accept,
              contentPadding: EdgeInsets.zero,
              onChanged: (value) => setState(() => _accept = value ?? false),
              title: const Text(
                'Revisei as divergências e quero manter os valores informados',
              ),
            ),
          CheckboxListTile(
            value: _reviewed,
            contentPadding: EdgeInsets.zero,
            onChanged: (value) => setState(() => _reviewed = value ?? false),
            title: const Text(
              'Conferi os ativos, a instituição, a data e os valores',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed:
                _drafts.isEmpty ||
                    hasErrors ||
                    !_reviewed ||
                    (hasWarnings && !_accept)
                ? null
                : () => Navigator.of(
                    context,
                  ).pop(InvestmentReviewResult(_drafts, _accept)),
            child: const Text('Salvar posições revisadas'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _PositionEditor extends StatefulWidget {
  const _PositionEditor({required this.draft, required this.hideAmounts});
  final InvestmentDraft draft;
  final bool hideAmounts;
  @override
  State<_PositionEditor> createState() => _PositionEditorState();
}

class _PositionEditorState extends State<_PositionEditor> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _fields;
  late bool _hidden;
  @override
  void initState() {
    super.initState();
    _hidden = widget.hideAmounts;
    final d = widget.draft;
    _fields = {
      'ticker': TextEditingController(text: d.ticker),
      'institution': TextEditingController(text: d.institution),
      'capturedAt': TextEditingController(text: d.capturedAt),
      'quantityMicros': TextEditingController(
        text: d.quantityMicros == null
            ? ''
            : investmentQuantityLabel(d.quantityMicros!),
      ),
      for (final key in [
        'averagePriceCents',
        'costCents',
        'currentValueCents',
        'quoteCents',
        'resultCents',
      ])
        key: TextEditingController(
          text: d.values[key] is int
              ? ((d.values[key] as int) / 100)
                    .toStringAsFixed(2)
                    .replaceAll('.', ',')
              : '',
        ),
    };
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _done() {
    if (!_form.currentState!.validate()) return;
    int? money(String key) => _fields[key]!.text.trim().isEmpty
        ? null
        : _parseMoney(_fields[key]!.text);
    final draft = InvestmentDraft(
      ticker: _fields['ticker']!.text.trim().toUpperCase(),
      institution: _fields['institution']!.text.trim(),
      capturedAt: _fields['capturedAt']!.text.trim(),
      quantityMicros: parseInvestmentQuantity(_fields['quantityMicros']!.text),
      averagePriceCents: money('averagePriceCents'),
      costCents: money('costCents'),
      currentValueCents: money('currentValueCents'),
      quoteCents: money('quoteCents'),
      resultCents: money('resultCents'),
    );
    if (draft.errors.isNotEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(draft.errors.first)));
      return;
    }
    Navigator.of(context).pop(draft);
  }

  int? _parseMoney(String text) {
    final value = text.trim().replaceAll(RegExp(r'^R\$\s*'), '');
    final negative = value.startsWith('-');
    final absolute = negative ? value.substring(1) : value;
    var digits = absolute;
    if (RegExp(r'^\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?$').hasMatch(digits)) {
      digits = digits.replaceAll('.', '');
    }
    final match = RegExp(r'^(\d{1,12})(?:[.,](\d{1,2}))?$').firstMatch(digits);
    if (match == null) return null;
    final cents =
        int.parse(match[1]!) * 100 +
        int.parse((match[2] ?? '').padRight(2, '0'));
    return negative ? -cents : cents;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Editar posição'),
      actions: [
        IconButton(
          tooltip: _hidden ? 'Mostrar valores para revisar' : 'Ocultar valores',
          onPressed: () => setState(() => _hidden = !_hidden),
          icon: NeoIcon(_hidden ? NeoSymbol.eyeOff : NeoSymbol.eye),
        ),
      ],
    ),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Preencha somente os dados disponíveis. Deixe em branco os campos desconhecidos.',
          ),
          const SizedBox(height: 16),
          for (final (key, label) in [
            ('ticker', 'Código do ativo'),
            ('institution', 'Instituição'),
            ('capturedAt', 'Data da posição (AAAA-MM-DD)'),
            ('quantityMicros', 'Quantidade (até 6 casas decimais)'),
            ('averagePriceCents', 'Preço médio (R\$)'),
            ('costCents', 'Custo total (R\$)'),
            ('currentValueCents', 'Valor atual (R\$)'),
            ('quoteCents', 'Cotação (R\$)'),
            ('resultCents', 'Resultado (R\$; negativo para perda)'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: TextFormField(
                controller: _fields[key],
                obscureText:
                    _hidden &&
                    !['ticker', 'institution', 'capturedAt'].contains(key),
                decoration: InputDecoration(labelText: label),
                keyboardType:
                    ['ticker', 'institution', 'capturedAt'].contains(key)
                    ? TextInputType.text
                    : const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                textCapitalization: key == 'ticker'
                    ? TextCapitalization.characters
                    : TextCapitalization.none,
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (key == 'ticker') {
                    return RegExp(
                          r'^[A-Z]{4}\d{1,2}(?:F)?$',
                        ).hasMatch(text.toUpperCase())
                        ? null
                        : 'Informe o código do ativo.';
                  }
                  if (key == 'institution') {
                    return text.isNotEmpty && text.length <= 100
                        ? null
                        : 'Informe a instituição.';
                  }
                  if (key == 'capturedAt') {
                    return validInvestmentDate(text)
                        ? null
                        : 'Use uma data válida em AAAA-MM-DD.';
                  }
                  if (text.isEmpty) return null;
                  if (key == 'quantityMicros') {
                    return parseInvestmentQuantity(text) == null
                        ? 'Use até 6 casas decimais.'
                        : null;
                  }
                  final parsed = _parseMoney(text);
                  if (parsed == null) {
                    return 'Use um valor com até 2 casas decimais.';
                  }
                  if (key != 'resultCents' && parsed < 0) {
                    return 'Informe um valor positivo ou zero.';
                  }
                  return null;
                },
              ),
            ),
          FilledButton(onPressed: _done, child: const Text('Concluir edição')),
        ],
      ),
    ),
  );
}

class _BrokerageNoteCard extends StatelessWidget {
  const _BrokerageNoteCard({required this.note, required this.hideAmounts});
  final Map<String, dynamic> note;
  final bool hideAmounts;
  @override
  Widget build(BuildContext context) => NeoSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          note['type'] == 'rental' ? 'Nota de aluguel' : 'Resumo de operações',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text('${note['institution']}'),
        const SizedBox(height: 8),
        Text(
          'Pregão: ${note['operationDate'] == null ? 'Não informado' : _date('${note['operationDate']}')}',
        ),
        Text(
          'Liquidação: ${note['settlementDate'] == null ? 'Não informada' : _date('${note['settlementDate']}')}',
        ),
        Text(
          'Líquido da nota: ${_money(note['settlementCents'] as int?, hideAmounts)}',
        ),
        Text(
          'Papéis: ${(note['papers'] as List? ?? const []).isEmpty ? 'Não informados' : (note['papers'] as List).join(', ')}',
        ),
        if (note['partial'] == true)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Resumo parcial. Abra Detalhes ou consulte a nota completa para conferir os dados faltantes.',
            ),
          ),
      ],
    ),
  );
}

class _NotesReviewPage extends StatefulWidget {
  const _NotesReviewPage({required this.drafts, required this.hideAmounts});
  final List<BrokerageNoteDraft> drafts;
  final bool hideAmounts;
  @override
  State<_NotesReviewPage> createState() => _NotesReviewPageState();
}

class _NotesReviewPageState extends State<_NotesReviewPage> {
  late List<BrokerageNoteDraft> _drafts;
  late bool _hidden;
  bool _reviewed = false;
  @override
  void initState() {
    super.initState();
    _drafts = [...widget.drafts];
    _hidden = widget.hideAmounts;
  }

  Future<void> _edit(int index) async {
    final value = await Navigator.of(context).push<BrokerageNoteDraft>(
      MaterialPageRoute(
        builder: (_) =>
            _NoteEditor(draft: _drafts[index], hideAmounts: _hidden),
      ),
    );
    if (value != null && mounted) {
      setState(() {
        _drafts[index] = value;
        _reviewed = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Revisar notas'),
      actions: [
        IconButton(
          tooltip: _hidden ? 'Mostrar valores para revisar' : 'Ocultar valores',
          onPressed: () => setState(() => _hidden = !_hidden),
          icon: NeoIcon(_hidden ? NeoSymbol.eyeOff : NeoSymbol.eye),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Confira os resumos com o documento original. Os dados não serão convertidos em compras, vendas ou posições.',
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < _drafts.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BrokerageNoteCard(
                  note: {
                    'type': _drafts[i].type,
                    'institution': _drafts[i].institution,
                    'operationDate': _drafts[i].operationDate,
                    'settlementDate': _drafts[i].settlementDate,
                    'settlementCents': _drafts[i].settlementCents,
                    'papers': _drafts[i].papers,
                    'partial': _drafts[i].partial,
                  },
                  hideAmounts: _hidden,
                ),
                for (final note in _drafts[i].notes) Text(note),
                for (final error in _drafts[i].errors)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => _edit(i),
                      child: const Text('Editar resumo'),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _drafts.removeAt(i);
                        _reviewed = false;
                      }),
                      child: const Text('Excluir da prévia'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _reviewed,
          onChanged: (value) => setState(() => _reviewed = value ?? false),
          title: const Text(
            'Conferi a instituição, as datas, o líquido e os papéis disponíveis',
          ),
        ),
        FilledButton(
          onPressed:
              !_reviewed ||
                  _drafts.isEmpty ||
                  _drafts.any((d) => d.errors.isNotEmpty)
              ? null
              : () => Navigator.of(context).pop(_drafts),
          child: const Text('Salvar notas revisadas'),
        ),
        const SizedBox(height: 24),
      ],
    ),
  );
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({required this.draft, required this.hideAmounts});
  final BrokerageNoteDraft draft;
  final bool hideAmounts;
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final Map<String, TextEditingController> _fields;
  late String _type;
  late bool _partial;
  late bool _hidden;
  String? _error;
  @override
  void initState() {
    super.initState();
    final d = widget.draft;
    _type = d.type;
    _partial = d.partial;
    _hidden = widget.hideAmounts;
    _fields = {
      'institution': TextEditingController(text: d.institution),
      'operationDate': TextEditingController(text: d.operationDate ?? ''),
      'settlementDate': TextEditingController(text: d.settlementDate ?? ''),
      'settlementCents': TextEditingController(
        text: d.settlementCents == null
            ? ''
            : (d.settlementCents! / 100)
                  .toStringAsFixed(2)
                  .replaceAll('.', ','),
      ),
      'papers': TextEditingController(text: d.papers.join(', ')),
    };
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _done() {
    final net = _fields['settlementCents']!.text.trim();
    if (net.isNotEmpty && parseMoney(net) == null) {
      setState(() => _error = 'Informe o líquido com até duas casas decimais.');
      return;
    }
    final draft = widget.draft.copyWith(
      institution: _fields['institution']!.text.trim(),
      type: _type,
      partial: _partial,
      operationDate: _fields['operationDate']!.text.trim().isEmpty
          ? null
          : _fields['operationDate']!.text.trim(),
      settlementDate: _fields['settlementDate']!.text.trim().isEmpty
          ? null
          : _fields['settlementDate']!.text.trim(),
      settlementCents: net.isEmpty ? null : parseMoney(net),
      papers: _fields['papers']!.text
          .toUpperCase()
          .split(RegExp(r'[,;\s]+'))
          .where((p) => p.isNotEmpty)
          .toSet()
          .toList(),
    );
    if (draft.errors.isNotEmpty) {
      setState(() => _error = draft.errors.join('\n'));
      return;
    }
    Navigator.of(context).pop(draft);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Editar resumo'),
      actions: [
        IconButton(
          tooltip: _hidden ? 'Mostrar valores para revisar' : 'Ocultar valores',
          onPressed: () => setState(() => _hidden = !_hidden),
          icon: NeoIcon(_hidden ? NeoSymbol.eyeOff : NeoSymbol.eye),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Preencha apenas os dados conhecidos. Deixe em branco os campos ausentes no resumo.',
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _type,
          decoration: const InputDecoration(labelText: 'Tipo de nota'),
          items: const [
            DropdownMenuItem(
              value: 'summary',
              child: Text('Resumo de operações'),
            ),
            DropdownMenuItem(value: 'rental', child: Text('Aluguel de ativos')),
          ],
          onChanged: (value) => setState(() => _type = value ?? 'summary'),
        ),
        const SizedBox(height: 16),
        for (final (key, label) in [
          ('institution', 'Instituição'),
          ('operationDate', 'Data do pregão (AAAA-MM-DD)'),
          ('settlementDate', 'Data da liquidação (AAAA-MM-DD)'),
          (
            'settlementCents',
            'Líquido da nota (R\$; sinal conforme documento)',
          ),
          ('papers', 'Papéis informados (separados por vírgula)'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: TextField(
              controller: _fields[key],
              obscureText: key == 'settlementCents' && _hidden,
              decoration: InputDecoration(labelText: label),
              keyboardType: key == 'settlementCents'
                  ? const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    )
                  : TextInputType.text,
            ),
          ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _partial,
          onChanged: (value) => setState(() => _partial = value ?? true),
          title: const Text('Resumo parcial ou lista de papéis incompleta'),
        ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        FilledButton(onPressed: _done, child: const Text('Concluir resumo')),
      ],
    ),
  );
}
