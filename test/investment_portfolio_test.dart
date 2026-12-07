import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/investment_portfolio.dart';

void main() {
  const first = InvestmentDraft(
    ticker: 'ABCD3',
    institution: 'Banco Exemplo',
    capturedAt: '2026-11-15',
    quantityMicros: 10000000,
    averagePriceCents: 1000,
    costCents: 10000,
    quoteCents: 1200,
    currentValueCents: 12000,
    resultCents: 2000,
  );
  Map<String, dynamic> ledger() => {
    'entries': [
      {'id': 'untouched', 'amount': 456},
    ],
    'cards': [],
    'other': {'preserved': true},
  };

  test(
    'quantity parses fixed precision, grouping and rejects excess precision',
    () {
      expect(parseInvestmentQuantity('12,345678'), 12345678);
      expect(parseInvestmentQuantity('1.234,5'), 1234500000);
      expect(parseInvestmentQuantity('-1'), isNull);
      expect(parseInvestmentQuantity('0,1234567'), isNull);
      expect(parseInvestmentQuantity('NaN'), isNull);
      expect(investmentQuantityLabel(12345678), '12,345678');
      expect(investmentQuantityLabel(12000000), '12');
      expect(investmentQuantityLabel(100000), '0,1');
    },
  );

  test(
    'synthetic partial screenshot extracts each asset without global totals',
    () {
      final rows = parseInvestmentCapture(
        '''
Total investido R\$ 9.999,00
Atualizado em 03/12/2026
ABCD3
R\$ 108,00 ↓ R\$ 12,00
Quantidade 6
Preço Médio R\$ 20,00
Custo Médio R\$ 120,00
Cotação (Há 15 min) R\$ 18,00
Peso 1,08%
WXYZ4
R\$ 210,00 ↑ R\$ 10,00
Quantidade 10
Preço Médio R\$ 20,00
Custo Médio R\$ 200,00
Cotação (Há 15 min) R\$ 21,00
''',
        capturedAt: '2026-12-07',
        institution: 'Banco Exemplo',
      );
      expect(rows, hasLength(2));
      expect(rows[0].capturedAt, '2026-12-03');
      expect(rows[0].quantityMicros, 6000000);
      expect(rows[0].currentValueCents, 10800);
      expect(rows[0].costCents, 12000);
      expect(rows[0].averagePriceCents, 2000);
      expect(rows[0].quoteCents, 1800);
      expect(rows[0].resultCents, -1200);
      expect(rows[1].currentValueCents, 21000);
      expect(rows[1].resultCents, 1000);
      expect(rows.every((r) => r.inconsistencies.isEmpty), isTrue);
    },
  );

  test(
    'labels on separate lines preserve absent fields and unknown result sign',
    () {
      final row = parseInvestmentCapture('''
ABCD3
R\$ 108,00 R\$ 12,00
Quantidade
6
Preço Médio
R\$ 20,00
''', capturedAt: '2026-12-07').single;
      expect(row.quantityMicros, 6000000);
      expect(row.averagePriceCents, 2000);
      expect(row.costCents, isNull);
      expect(row.quoteCents, isNull);
      expect(row.resultCents, isNull);
      expect(
        row.errors,
        contains('Informe a instituição (até 100 caracteres).'),
      );
    },
  );

  test('no recognized ticker produces no invented position', () {
    expect(
      parseInvestmentCapture('Saldo geral R\$ 42,00', capturedAt: '2026-12-07'),
      isEmpty,
    );
  });

  test('inconsistent values require a separate explicit review', () {
    const bad = InvestmentDraft(
      ticker: 'ABCD3',
      institution: 'Banco Exemplo',
      capturedAt: '2026-12-01',
      quantityMicros: 10000000,
      averagePriceCents: 1000,
      costCents: 500,
      quoteCents: 1000,
      currentValueCents: 20000,
      resultCents: 10,
    );
    expect(bad.inconsistencies, hasLength(3));
    expect(
      () => saveInvestmentSnapshots(ledger(), [bad], reviewed: true),
      throwsFormatException,
    );
    final saved = saveInvestmentSnapshots(
      ledger(),
      [bad],
      reviewed: true,
      acceptInconsistencies: true,
    );
    expect(
      investmentRecords(
        saved,
        'investmentSnapshots',
      ).single['reviewedInconsistencies'],
      isTrue,
    );
  });

  test('unit price rounding tolerance avoids false warnings', () {
    const rounded = InvestmentDraft(
      ticker: 'ABCD3',
      institution: 'Banco Exemplo',
      capturedAt: '2026-12-01',
      quantityMicros: 100000000,
      averagePriceCents: 1000,
      costCents: 100040,
    );
    expect(rounded.inconsistencies, isEmpty);
  });

  test('saving requires review and does not mutate financial movements', () {
    final original = ledger();
    expect(
      () => saveInvestmentSnapshots(original, [first], reviewed: false),
      throwsFormatException,
    );
    final saved = saveInvestmentSnapshots(original, [first], reviewed: true);
    expect(original.containsKey('investmentPositions'), isFalse);
    expect(saved['entries'], original['entries']);
    expect(saved['other'], original['other']);
    expect(saved['investmentPositions'], hasLength(1));
    expect(saved['investmentSnapshots'], hasLength(1));
  });

  test(
    'repeat import is idempotent, even after JSON persistence and institution spacing',
    () {
      final once = saveInvestmentSnapshots(ledger(), [first], reviewed: true);
      final twice = saveInvestmentSnapshots(
        Map<String, dynamic>.from(jsonDecode(jsonEncode(once)) as Map),
        [first.withIdentity(institution: '  BANCO   EXEMPLO ')],
        reviewed: true,
      );
      expect(twice['investmentPositions'], hasLength(1));
      expect(twice['investmentSnapshots'], hasLength(1));
    },
  );

  test('later evidence updates position and preserves dated history', () {
    final once = saveInvestmentSnapshots(ledger(), [first], reviewed: true);
    const later = InvestmentDraft(
      ticker: 'ABCD3',
      institution: 'Banco Exemplo',
      capturedAt: '2026-12-01',
      currentValueCents: 15000,
    );
    final saved = saveInvestmentSnapshots(once, [later], reviewed: true);
    expect(saved['investmentPositions'], hasLength(1));
    expect(saved['investmentSnapshots'], hasLength(2));
    expect(
      currentInvestmentPositions(saved).single['currentValueCents'],
      15000,
    );
    expect(
      currentInvestmentPositions(
        saved,
        throughMonth: '2026-11',
      ).single['currentValueCents'],
      12000,
    );
    expect(currentInvestmentPositions(saved, throughMonth: '2026-10'), isEmpty);
    final id = currentInvestmentPositions(saved).single['positionId'] as String;
    expect(investmentHistory(saved, id).map((s) => s['capturedAt']), [
      '2026-11-15',
      '2026-12-01',
    ]);
  });

  test('older imported evidence never overwrites a newer snapshot', () {
    final saved = saveInvestmentSnapshots(ledger(), [
      first.withIdentity(capturedAt: '2026-12-01'),
      first,
    ], reviewed: true);
    expect(
      currentInvestmentPositions(saved).single['capturedAt'],
      '2026-12-01',
    );
  });

  test('different institutions keep separate holdings of the same ticker', () {
    final saved = saveInvestmentSnapshots(ledger(), [
      first,
      first.withIdentity(institution: 'Outra Instituição'),
    ], reviewed: true);
    expect(saved['investmentPositions'], hasLength(2));
    expect(currentInvestmentPositions(saved), hasLength(2));
  });

  test('same-date correction preserves original evidence and is current', () {
    final initial = saveInvestmentSnapshots(ledger(), [first], reviewed: true);
    final corrected = InvestmentDraft(
      ticker: first.ticker,
      institution: first.institution,
      capturedAt: first.capturedAt,
      currentValueCents: 13000,
    );
    final saved = saveInvestmentSnapshots(initial, [corrected], reviewed: true);
    expect(saved['investmentSnapshots'], hasLength(2));
    expect(
      currentInvestmentPositions(saved).single['currentValueCents'],
      13000,
    );
    final repeatedOld = saveInvestmentSnapshots(saved, [first], reviewed: true);
    expect(
      currentInvestmentPositions(repeatedOld).single['currentValueCents'],
      13000,
    );
  });

  test('invalid dates, empty evidence, negative positions cannot be saved', () {
    expect(validInvestmentDate('2026-02-30'), isFalse);
    expect(validInvestmentDate('2026-2-01'), isFalse);
    expect(validInvestmentDate('2026-02-28'), isTrue);
    expect(
      () => saveInvestmentSnapshots(ledger(), [
        first.withIdentity(capturedAt: '2026-02-30'),
      ], reviewed: true),
      throwsFormatException,
    );
    const negative = InvestmentDraft(
      ticker: 'ABCD3',
      institution: 'Banco Exemplo',
      capturedAt: '2026-12-01',
      costCents: -100,
    );
    expect(
      () => saveInvestmentSnapshots(ledger(), [negative], reviewed: true),
      throwsFormatException,
    );
    expect(
      () => saveInvestmentSnapshots(ledger(), [], reviewed: true),
      throwsFormatException,
    );
  });
}
