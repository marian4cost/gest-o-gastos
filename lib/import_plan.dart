import 'dart:convert';
import 'sheet_reader.dart';

class ImportItem {
  const ImportItem({
    required this.id,
    required this.title,
    required this.detail,
    required this.kind,
    required this.record,
    this.selectable = true,
    this.selectedByDefault = true,
  });
  final String id, title, detail, kind;
  final Map<String, dynamic>? record;
  final bool selectable, selectedByDefault;
}

class ImportPlan {
  const ImportPlan(this.items, this.source);
  final List<ImportItem> items;
  final Map<String, dynamic> source;
  Map<String, dynamic> apply(Set<String> selectedIds) {
    final next = Map<String, dynamic>.from(jsonDecode(jsonEncode(source)));
    for (final key in ['cards', 'entries', 'purchases', 'payments']) {
      next.putIfAbsent(key, () => <dynamic>[]);
    }
    for (final item in items.where(
      (i) => selectedIds.contains(i.id) && i.selectable && i.record != null,
    )) {
      final key = switch (item.kind) {
        'card' => 'cards',
        'purchase' => 'purchases',
        'payment' => 'payments',
        _ => 'entries',
      };
      final value = Map<String, dynamic>.from(item.record!);
      final list = next[key] as List;
      if (item.kind == 'purchase' &&
          !_maps(next, 'cards').any((card) => card['id'] == value['cardId'])) {
        throw const FormatException(
          'Selecione também o cartão vinculado à compra.',
        );
      }
      if (item.kind == 'payment' && !_fits(next, value)) {
        throw const FormatException(
          'O pagamento supera o saldo das compras selecionadas. Selecione as compras da fatura ou revise a seleção.',
        );
      }
      if (!list.any((v) => v is Map && v['id'] == value['id'])) list.add(value);
    }
    return next;
  }
}

class _C {
  _C(
    this.id,
    this.title,
    this.detail,
    this.kind,
    this.record, {
    this.ok = true,
  });
  final String id, title, kind;
  String detail;
  final Map<String, dynamic>? record;
  final bool ok;
  ImportItem freeze() => ImportItem(
    id: id,
    title: title,
    detail: detail,
    kind: kind,
    record: record,
    selectable: ok,
    selectedByDefault: ok,
  );
}

String _v(SheetRow r, String k) => (r.values[k] ?? '').trim();
String _n(Object? x) => (x ?? '')
    .toString()
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('à', 'a')
    .replaceAll('ã', 'a')
    .replaceAll('â', 'a')
    .replaceAll('é', 'e')
    .replaceAll('ê', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ô', 'o')
    .replaceAll('õ', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
    .trim();
String _month(String d) => d.length >= 7 ? d.substring(0, 7) : '';
int? _i(String s) => num.tryParse(s.replaceAll(',', '.'))?.toInt();
int? _money(String s) {
  s = s.trim().replaceAll(RegExp(r'R\$\s*', caseSensitive: false), '');
  if (RegExp(r'^[-+]?\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?$').hasMatch(s)) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^[-+]?\d{1,3}(?:,\d{3})+\.\d{1,2}$').hasMatch(s)) {
    s = s.replaceAll(',', '');
  } else {
    s = s.replaceAll(',', '.');
  }
  final x = num.tryParse(s);
  return x == null || !x.isFinite ? null : (x * 100).round();
}

String _brl(int n) =>
    'R\$ ${n ~/ 100},${(n.abs() % 100).toString().padLeft(2, '0')}';
String _id(String kind, Iterable<Object?> xs) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode('$kind|${xs.map(_n).join('|')}')) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return 'import-$kind-${h.toRadixString(16)}';
}

List<Map<String, dynamic>> _maps(Map<String, dynamic> s, String k) {
  final v = s[k];
  return v is List
      ? v.whereType<Map>().map((x) => Map<String, dynamic>.from(x)).toList()
      : [];
}

Map<String, dynamic>? _card(List<Map<String, dynamic>> xs, String name) {
  for (final x in xs) {
    if (_n(x['name']) == _n(name)) return x;
  }
  return null;
}

(int, int)? _part(String s) {
  final m = RegExp(r'^\s*(\d+)\s*/\s*(\d+)\s*$').firstMatch(s);
  if (m == null) return null;
  final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!);
  return a > 0 && b >= a ? (a, b) : null;
}

ImportPlan planImport(List<SheetRow> rows, Map<String, dynamic> state) {
  final out = <_C>[],
      cards = _maps(state, 'cards'),
      oldP = _maps(state, 'purchases'),
      oldE = _maps(state, 'entries'),
      oldPay = _maps(state, 'payments');
  final pending = <String, Map<String, dynamic>>{};
  for (final r in rows.where((r) => r.kind == 'card')) {
    final name = _v(r, 'card');
    if (name.isEmpty ||
        _card(cards, name) != null ||
        pending.containsKey(_n(name))) {
      continue;
    }
    final limit = _money(_v(r, 'limit')) ?? 0,
        closing = _i(_v(r, 'closingDay')),
        due = _i(_v(r, 'dueDay'));
    final rec = <String, dynamic>{
      'id': _id('card', [name]),
      'name': name,
      'limit': limit,
      'closingDay': closing,
      'dueDay': due,
    };
    pending[_n(name)] = rec;
    out.add(
      _C(
        rec['id'],
        'Cartão: $name',
        'Limite ${_brl(limit)} • fecha ${closing ?? 'a configurar'} • vence ${due ?? 'a configurar'} • ${r.sheet}, linha ${r.number}',
        'card',
        rec,
      ),
    );
  }
  Map<String, dynamic>? cardFor(String n) => _card(cards, n) ?? pending[_n(n)];
  final pr = rows.where((r) => r.kind == 'purchase').toList(),
      groups = <String, List<SheetRow>>{},
      loose = <SheetRow>[];
  for (final r in pr) {
    final part = _part(_v(r, 'part')), count = _i(_v(r, 'count')) ?? part?.$2;
    if (part == null || count == null || count < 2) {
      loose.add(r);
      continue;
    }
    final key = [
      _n(_v(r, 'card')),
      _v(r, 'date'),
      _n(_v(r, 'description')),
      _n(_v(r, 'category')),
      count,
      _money(_v(r, 'amount')),
    ].join('|');
    groups.putIfAbsent(key, () => []).add(r);
  }
  for (final g in groups.values) {
    final r = g.first, count = _i(_v(r, 'count')) ?? _part(_v(r, 'part'))!.$2;
    final parts = g.map((x) => _part(_v(x, 'part'))?.$1).toList();
    final values = g.map((x) => _money(_v(x, 'partAmount'))).toList();
    final total = _money(_v(r, 'amount')) ?? 0;
    final starts = <String>{};
    for (var i = 0; i < g.length; i++) {
      final partNumber = parts[i];
      if (partNumber == null || partNumber > count) continue;
      final installmentMonth = _v(g[i], 'firstMonth');
      if (_validMonth(installmentMonth)) {
        starts.add(_shiftMonth(installmentMonth, 1 - partNumber));
      }
    }
    final complete =
        count <= 120 &&
        starts.length == 1 &&
        starts.single.compareTo(_month(_v(r, 'date'))) >= 0 &&
        g.every(
          (row) =>
              _validMonth(_v(row, 'firstMonth')) &&
              _part(_v(row, 'part'))?.$2 == count,
        ) &&
        parts.every(
          (number) => number != null && number >= 1 && number <= count,
        ) &&
        parts.whereType<int>().toSet().length == parts.length &&
        values.asMap().entries.every((entry) {
          final number = parts[entry.key];
          final amount = entry.value;
          return amount == null ||
              number == null ||
              amount == _installment(total, count, number);
        }) &&
        total > 0 &&
        count <= total;
    final card = cardFor(_v(r, 'card'));
    if (card == null) {
      out.add(
        _C(
          _id('review', [r.sheet, r.number]),
          'Revisar compra: ${_v(r, 'description')}',
          'Cartão não identificado • ${r.sheet}, linha ${r.number}',
          'purchase',
          null,
          ok: false,
        ),
      );
      continue;
    }
    final start = starts.length == 1 ? starts.single : '';
    final rec = <String, dynamic>{
      'id': _id('purchase', [
        card['id'],
        _v(r, 'date'),
        _n(_v(r, 'description')),
        total,
        count,
        start,
      ]),
      'cardId': card['id'],
      'date': _v(r, 'date'),
      'description': _v(r, 'description'),
      'category': _v(r, 'category').isEmpty
          ? 'Sem categoria'
          : _v(r, 'category'),
      'amount': total,
      'count': count,
      'firstMonth': start,
    };
    final dup = oldP.any(
      (x) =>
          x['cardId'] == card['id'] &&
          x['date'] == rec['date'] &&
          _n(x['description']) == _n(rec['description']) &&
          x['amount'] == total &&
          x['count'] == count,
    );
    final clash = out.any(
      (x) => x.kind == 'purchase' && x.record?['id'] == rec['id'],
    );
    final sched = complete
        ? _schedule(start, total, count)
        : 'Confira as parcelas na planilha';
    final review = !complete || dup || clash;
    out.add(
      _C(
        rec['id'],
        'Compra parcelada: ${rec['description']}',
        '${_brl(total)} em $count parcelas • $sched • ${g.map((x) => '${x.sheet}, linha ${x.number}').join('; ')}${g.length < count ? ' • cronograma inferido das linhas existentes' : ''}${!complete ? ' • mês, número ou valor da parcela divergente, revisar' : ''}${clash ? ' • duplicata ambígua, revisar' : ''}${dup ? ' • já importada' : ''}',
        'purchase',
        review ? null : rec,
        ok: !review,
      ),
    );
  }
  for (final r in loose) {
    final card = cardFor(_v(r, 'card')),
        date = _v(r, 'date'),
        desc = _v(r, 'description'),
        count = _i(_v(r, 'count')) ?? 1;
    final amount =
        _money(_v(r, 'amount')) ?? ((_money(_v(r, 'partAmount')) ?? 0) * count);
    if (card == null || date.isEmpty || desc.isEmpty) {
      out.add(
        _C(
          _id('review', [r.sheet, r.number]),
          'Revisar compra: $desc',
          'Cartão, data ou descrição ausente • ${r.sheet}, linha ${r.number}',
          'purchase',
          null,
          ok: false,
        ),
      );
      continue;
    }
    final rowMonth = _v(r, 'firstMonth').isEmpty
        ? _month(date)
        : _v(r, 'firstMonth');
    final part = _part(_v(r, 'part'));
    final start = !_validMonth(rowMonth)
        ? ''
        : part == null
        ? rowMonth
        : _shiftMonth(rowMonth, 1 - part.$1);
    final rec = <String, dynamic>{
      'id': _id('purchase', [card['id'], date, _n(desc), amount, count, start]),
      'cardId': card['id'],
      'date': date,
      'description': desc,
      'category': _v(r, 'category').isEmpty
          ? 'Sem categoria'
          : _v(r, 'category'),
      'amount': amount,
      'count': count,
      'firstMonth': start,
    };
    final dup = oldP.any(
      (x) =>
          x['cardId'] == card['id'] &&
          x['date'] == date &&
          _n(x['description']) == _n(desc) &&
          x['amount'] == amount &&
          x['count'] == count,
    );
    final installmentValue = _money(_v(r, 'partAmount'));
    final consistentPart =
        part == null ||
        (part.$2 == count &&
            part.$1 <= count &&
            (installmentValue == null ||
                installmentValue == _installment(amount, count, part.$1)));
    final ambiguous = count > 1 && part == null;
    final valid =
        _validMonth(start) &&
        start.compareTo(_month(date)) >= 0 &&
        amount > 0 &&
        count >= 1 &&
        count <= 120 &&
        count <= amount;
    final review = dup || !consistentPart || ambiguous || !valid;
    out.add(
      _C(
        rec['id'],
        'Compra: $desc',
        '${_brl(amount)} • $count parcelas • ${valid ? _schedule(start, amount, count) : 'Confira o valor, o mês e a quantidade de parcelas'} • ${r.sheet}, linha ${r.number}${part != null ? ' • fatura inicial inferida pela parcela ${part.$1}' : ''}${!consistentPart ? ' • valor da parcela divergente' : ''}${ambiguous ? ' • identifique a parcela para inferir o mês inicial' : ''}${dup ? ' • já importada' : ''}',
        'purchase',
        review ? null : rec,
        ok: !review,
      ),
    );
  }
  for (final r in rows.where(
    (r) => r.kind == 'income' || r.kind == 'expense',
  )) {
    final date = _v(r, 'date'),
        desc = _v(r, 'description'),
        amount = _money(_v(r, 'amount'));
    if (_isPayment(r)) continue;
    if (r.values['incomplete'] == 'true') {
      out.add(
        _C(
          _id('review-row', [r.sheet, r.number]),
          'Revisar lançamento: $desc',
          'Campos ausentes: ${r.values['missing'] ?? 'dados obrigatórios'} • ${r.sheet}, linha ${r.number}',
          'review',
          null,
          ok: false,
        ),
      );
      continue;
    }
    if (date.isEmpty || desc.isEmpty || amount == null || amount <= 0) {
      out.add(
        _C(
          _id('review-row', [r.sheet, r.number]),
          'Revisar lançamento: $desc',
          'Data ou valor inválido • ${r.sheet}, linha ${r.number}',
          'review',
          null,
          ok: false,
        ),
      );
      continue;
    }
    final rec = <String, dynamic>{
      'id': _id(r.kind, [date, desc, amount, r.sheet, r.number]),
      'kind': r.kind,
      'date': date,
      'description': desc,
      'amount': amount,
      'type': _v(r, 'type'),
      'method': _v(r, 'method'),
      'party': _v(r, 'party'),
      'category': _v(r, 'category'),
      'status':
          _v(r, 'status') == 'pending' ||
              _n(_v(r, 'status')).contains('pendente')
          ? 'pending'
          : 'settled',
      'recurring': ['sim', 's', 'true'].contains(_n(_v(r, 'recurring'))),
    };
    final dup = oldE.any(
      (x) =>
          x['kind'] == r.kind &&
          x['date'] == date &&
          _n(x['description']) == _n(desc) &&
          x['amount'] == amount,
    );
    final credit =
        _n(_v(r, 'method')).contains('credito') ||
        _n(_v(r, 'method')).contains('cartao');
    final creditExpense = r.kind == 'expense' && credit;
    final collision =
        r.kind == 'expense' &&
        credit &&
        pr.any(
          (x) =>
              _v(x, 'date') == date &&
              _n(_v(x, 'description')) == _n(desc) &&
              (_money(_v(x, 'partAmount')) == amount ||
                  _money(_v(x, 'amount')) == amount),
        );
    final review = dup || collision || creditExpense;
    out.add(
      _C(
        rec['id'],
        '${r.kind == 'income' ? 'Receita' : 'Despesa'}: $desc',
        '$date • ${_brl(amount)} • ${r.sheet}, linha ${r.number}${dup ? ' • já importado' : ''}${collision ? ' • pode duplicar compra de cartão' : ''}${creditExpense && !collision ? ' • revisão: confirme se é parcela ou encargo do cartão' : ''}',
        r.kind,
        review ? null : rec,
        ok: !review,
      ),
    );
  }
  final proposedPurchases = [
    ...oldP,
    ...out
        .where((item) => item.kind == 'purchase' && item.record != null)
        .map((item) => item.record!),
  ];
  _payments(rows, out, cards, pending, proposedPurchases, oldPay);
  return ImportPlan(out.map((x) => x.freeze()).toList(), state);
}

void _payments(
  List<SheetRow> rows,
  List<_C> out,
  List<Map<String, dynamic>> cards,
  Map<String, Map<String, dynamic>> pending,
  List<Map<String, dynamic>> purchases,
  List<Map<String, dynamic>> old,
) {
  final simulatedPayments = List<Map<String, dynamic>>.from(old);
  for (final r in rows.where((x) => x.kind == 'expense')) {
    if (!_isPayment(r)) continue;
    final name = _v(r, 'card').isEmpty
            ? _inferCard(r, cards, pending)
            : _v(r, 'card'),
        card = _card(cards, name) ?? pending[_n(name)],
        date = _v(r, 'date');
    final month = _v(r, 'firstMonth').isEmpty
            ? (_invoiceMonth(_v(r, 'description'), date) ?? '')
            : _v(r, 'firstMonth'),
        amount = _money(_v(r, 'amount'));
    final balance = card == null
        ? 0
        : _balance(card['id'].toString(), month, purchases, simulatedPayments);
    final dup =
        card != null &&
        old.any(
          (p) =>
              p['cardId'] == card['id'] &&
              p['month'] == month &&
              p['date'] == date &&
              p['amount'] == amount,
        );
    final outflow = rows.any(
      (x) =>
          x.number != r.number &&
          x.kind == 'expense' &&
          _v(x, 'date') == date &&
          _money(_v(x, 'amount')) == amount &&
          _n(_v(x, 'description')).contains('fatura'),
    );
    final rec = card == null || amount == null
        ? null
        : <String, dynamic>{
            'id': _id('payment', [card['id'], month, date, amount]),
            'cardId': card['id'],
            'month': month,
            'date': date,
            'amount': amount,
          };
    final valid =
        date.isNotEmpty &&
        amount != null &&
        amount > 0 &&
        _validMonth(month) &&
        _v(r, 'status') != 'pending';
    final review =
        rec == null ||
        !valid ||
        dup ||
        balance <= 0 ||
        amount > balance ||
        outflow;
    final reason = card == null
        ? 'associe o cartão'
        : dup
        ? 'já importado'
        : outflow
        ? 'saída também consta como despesa'
        : month.isEmpty
        ? 'mês de referência não identificado'
        : !valid
        ? 'confira a data, o valor e a confirmação do pagamento'
        : balance <= 0
        ? 'importe compras antes do pagamento'
        : amount > balance
        ? 'supera saldo ${_brl(balance)}'
        : '';
    out.add(
      _C(
        rec?['id'] as String? ?? _id('payment-review', [r.sheet, r.number]),
        'Pagamento de fatura: ${name.isEmpty ? 'cartão a identificar' : name}',
        '$date • ${amount == null ? 'valor inválido' : _brl(amount)} • fatura ${month.isEmpty ? 'mês a identificar' : month} • ${r.sheet}, linha ${r.number}${review ? ' • revisar: $reason' : ''}',
        'payment',
        review ? null : rec,
        ok: !review,
      ),
    );
    if (!review) simulatedPayments.add(rec);
  }
}

int _balance(
  String card,
  String month,
  List<Map<String, dynamic>> purchases,
  List<Map<String, dynamic>> payments,
) {
  var sum = 0;
  for (final p in purchases.where((x) => x['cardId'] == card)) {
    final count = (p['count'] as num?)?.toInt() ?? 1,
        total = (p['amount'] as num?)?.toInt() ?? 0;
    final start = p['firstMonth']?.toString() ?? _month('${p['date']}'),
        offset = _offset(start, month);
    if (offset >= 0 && offset < count) {
      sum += total ~/ count + (offset < total % count ? 1 : 0);
    }
  }
  sum -= payments
      .where((p) => p['cardId'] == card && p['month'] == month)
      .fold<int>(0, (s, p) => s + ((p['amount'] as num?)?.toInt() ?? 0));
  return sum > 0 ? sum : 0;
}

int _offset(String a, String b) {
  final x = a.split('-'), y = b.split('-');
  if (x.length < 2 || y.length < 2) return -99999;
  return ((int.tryParse(y[0]) ?? 0) - (int.tryParse(x[0]) ?? 0)) * 12 +
      (int.tryParse(y[1]) ?? 0) -
      (int.tryParse(x[1]) ?? 0);
}

bool _fits(Map<String, dynamic> state, Map<String, dynamic> payment) {
  final amount = (payment['amount'] as num?)?.toInt() ?? 0;
  return amount > 0 &&
      amount <=
          _balance(
            payment['cardId'].toString(),
            payment['month'].toString(),
            _maps(state, 'purchases'),
            _maps(state, 'payments'),
          );
}

bool _isPayment(SheetRow row) {
  final text = _n(
    '${_v(row, 'type')} ${_v(row, 'description')} ${_v(row, 'method')}',
  );
  if (!text.contains('fatura') ||
      text.contains('juros') ||
      text.contains('parcelamento') ||
      text.contains('parcelada')) {
    return false;
  }
  return text.contains('pagamento') ||
      text.contains('pagar') ||
      text.contains('pagto') ||
      text.contains('fatura do cartao') ||
      text.startsWith('fatura cartao');
}

String _inferCard(
  SheetRow row,
  List<Map<String, dynamic>> cards,
  Map<String, Map<String, dynamic>> pending,
) {
  final text = ' ${_n(_v(row, 'description'))} ';
  final names =
      <String>[
            ...cards.map((card) => card['name'].toString()),
            ...pending.values.map((card) => card['name'].toString()),
          ]
          .where(
            (name) => _n(name).isNotEmpty && text.contains(' ${_n(name)} '),
          )
          .toSet();
  return names.length == 1 ? names.single : '';
}

String? _invoiceMonth(String description, String date) {
  final text = _n(description);
  final iso = RegExp(
    r'\b(20\d{2})[-/](0?[1-9]|1[0-2])\b',
  ).firstMatch(description);
  if (iso != null) return '${iso.group(1)}-${iso.group(2)!.padLeft(2, '0')}';
  final brazilian = RegExp(
    r'\b(0?[1-9]|1[0-2])/(20\d{2})\b',
  ).firstMatch(description);
  if (brazilian != null) {
    return '${brazilian.group(2)}-${brazilian.group(1)!.padLeft(2, '0')}';
  }
  final word = RegExp(
    r'\b(janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)\b',
  ).firstMatch(text);
  if (word == null) return null;
  const months = {
    'janeiro': '01',
    'fevereiro': '02',
    'marco': '03',
    'abril': '04',
    'maio': '05',
    'junho': '06',
    'julho': '07',
    'agosto': '08',
    'setembro': '09',
    'outubro': '10',
    'novembro': '11',
    'dezembro': '12',
  };
  var year = RegExp(r'\b(20\d{2})\b').firstMatch(text)?.group(1);
  if (year == null && date.length >= 7) {
    final transactionMonth = int.tryParse(date.substring(5, 7)) ?? 1;
    final invoiceMonth = int.parse(months[word.group(1)]!);
    final transactionYear = int.tryParse(date.substring(0, 4)) ?? 0;
    year =
        (invoiceMonth > transactionMonth
                ? transactionYear - 1
                : transactionYear)
            .toString();
  }
  return year == null ? null : '$year-${months[word.group(1)]}';
}

int _installment(int total, int count, int number) {
  final base = total ~/ count;
  return base + (number <= total - base * count ? 1 : 0);
}

bool _validMonth(String month) =>
    RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month);

String _schedule(String start, int total, int count) => List.generate(count, (
  index,
) {
  final number = index + 1;
  return '$number/$count em ${_shiftMonth(start, index)} • ${_brl(_installment(total, count, number))}';
}).join('; ');

String _shiftMonth(String month, int delta) {
  final parts = month.split('-');
  if (parts.length < 2) return '';
  final value = DateTime.utc(
    int.parse(parts[0]),
    int.parse(parts[1]) + delta,
    1,
  );
  return '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}';
}
