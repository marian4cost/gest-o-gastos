import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/finance.dart';
import 'package:gestao_gastos/statement_import.dart';
import 'package:gestao_gastos/statement_reader.dart';

Map<String, dynamic> _entry(
  String id,
  String description,
  String kind,
  int amount, {
  Map<String, dynamic> extra = const {},
}) => {
  'id': id,
  'description': description,
  'kind': kind,
  'amount': amount,
  'date': '2026-11-05',
  'status': 'settled',
  'category': 'Outros',
  ...extra,
};

Map<String, dynamic> _ledger(List<Map<String, dynamic>> entries) => {
  'entries': entries,
  'cards': <dynamic>[],
  'purchases': <dynamic>[],
  'payments': <dynamic>[],
};

void main() {
  test('recognizes explicit bank reserve and portfolio movement labels', () {
    const cases = [
      ('Dinheiro reservado Reserva exemplo 17d', 'reserve', 'contribution'),
      ('Aplicação no Meu Porquinho', 'reserve', 'contribution'),
      ('Aporte Caixinha Nubank', 'reserve', 'contribution'),
      ('Resgate da reserva', 'reserve', 'redemption'),
      ('Dinheiro resgatado Reserva exemplo', 'reserve', 'redemption'),
      ('Retirada do Porquinho', 'reserve', 'redemption'),
      ('Rendimento líquido da Caixinha', 'reserve', 'yield'),
      ('Aplicação CDB', 'portfolio', 'contribution'),
      ('Aplicação automática', 'portfolio', 'contribution'),
      ('Resgate de aplicação', 'portfolio', 'redemption'),
      ('Rendimento líquido da aplicação', 'portfolio', 'yield'),
      ('Dividendos de ações', 'portfolio', 'yield'),
      ('Juros sobre CDB', 'portfolio', 'yield'),
    ];
    for (final (description, group, kind) in cases) {
      final source = _entry('row', description, 'expense', 1901);
      final result = classifyInvestmentEntry(source);
      expect(result['accountGroup'], 'investment', reason: description);
      expect(result['investmentGroup'], group, reason: description);
      expect(result['investmentKind'], kind, reason: description);
      expect(result['kind'], 'expense');
      expect(result['amount'], 1901);
      expect(source.containsKey('accountGroup'), isFalse);
    }
  });

  test(
    'keeps generic Pix, work income, wallets and paid services ordinary',
    () {
      for (final description in [
        'Pix recebido de Pessoa Exemplo',
        'Pix recebido Caixinha da Ana',
        'Pix recebido Carteira de Investimentos Ltda',
        'Pix recebido Reserva de Emergência Ltda',
        'Salário mensal',
        'Salário CDB Rendimentos Ltda',
        'Rendimentos do trabalho',
        'Rendimento de serviços prestados',
        'Carteira digital',
        'Compra de carteira',
        'Reserva de hotel',
        'Aplicação de vacina',
        'Pagamento aplicação de película',
      ]) {
        final source = _entry('row', description, 'income', 10000);
        expect(isInvestmentEntry(source), isFalse, reason: description);
        expect(classifyInvestmentEntry(source), source);
      }
    },
  );

  test(
    'manual classification corrects automatic detection without data loss',
    () {
      final source = _entry(
        'manual',
        'Rendimento líquido da Caixinha',
        'income',
        157,
        extra: {
          'investmentClassification': 'manual',
          'accountGroup': 'general',
          'investmentGroup': 'reserve',
          'investmentKind': 'yield',
        },
      );
      expect(isInvestmentEntry(source), isFalse);
      expect(classifyInvestmentEntry(source), source);
      final explicit = classifyInvestmentEntry({
        ...source,
        'accountGroup': 'investment',
        'investmentGroup': 'portfolio',
        'investmentKind': 'redemption',
      });
      expect(investmentGroupOf(explicit), 'portfolio');
      expect(explicit['investmentKind'], 'redemption');
      expect(explicit['category'], 'Outros');
      final ambiguous = classifyInvestmentEntry({
        'description': 'Movimento manual',
        'accountGroup': 'investment',
        'investmentClassification': 'manual',
      });
      expect(ambiguous['investmentGroup'], 'portfolio');
      expect(ambiguous.containsKey('investmentKind'), isFalse);
    },
  );

  test(
    'ledger migration is idempotent and retains identities and collections',
    () {
      final source =
          _ledger([
              _entry('first', 'Dinheiro reservado Exemplo', 'expense', 12500),
              _entry(
                'second',
                'Dinheiro reservado Exemplo',
                'expense',
                12500,
                extra: {
                  'statementImportId': 'legacy-import-key',
                  'statementAccountKey': 'synthetic-account',
                  'overrides': {
                    '2026-12': {'status': 'pending', 'amount': 9900},
                  },
                },
              ),
            ])
            ..['investmentAssets'] = [
              {'id': 'asset', 'units': '1.25'},
            ]
            ..['futureCollection'] = {'custom': true};
      final original = jsonEncode(source);
      final classified = classifyLedgerInvestments(source);
      expect(jsonEncode(source), original);
      expect(classifyLedgerInvestments(classified), classified);
      expect(classified['investmentAssets'], source['investmentAssets']);
      expect(classified['futureCollection'], source['futureCollection']);
      final migrated = classified['entries'] as List;
      expect(migrated.map((row) => row['id']), ['first', 'second']);
      for (var i = 0; i < migrated.length; i++) {
        final old = (source['entries'] as List)[i] as Map;
        for (final key in old.keys) {
          expect(migrated[i][key], old[key], reason: '$key must survive');
        }
      }
    },
  );

  test(
    'imports investment signs and repeated rows with stable duplicate checks',
    () {
      final rows = [
        for (var i = 0; i < 2; i++)
          StatementRow(
            date: '2026-11-05',
            description: 'Dinheiro reservado Exemplo',
            cents: -12500,
            line: i + 1,
            externalId: null,
            accountKey: 'synthetic-account',
          ),
        const StatementRow(
          date: '2026-11-06',
          description: 'Resgate de aplicação',
          cents: 5000,
          line: 3,
          externalId: null,
          accountKey: 'synthetic-account',
        ),
        const StatementRow(
          date: '2026-11-07',
          description: 'Rendimento líquido da Caixinha',
          cents: 149,
          line: 4,
          externalId: null,
          accountKey: 'synthetic-account',
        ),
      ];
      final source = _ledger([]);
      final plan = planStatementImport(
        rows,
        source,
        from: '2026-11-01',
        to: '2026-11-30',
      );
      expect(plan.items.every((row) => row.selectable), isTrue);
      expect(plan.items.map((row) => row.kind), [
        'expense',
        'expense',
        'income',
        'income',
      ]);
      final result = plan.apply(plan.items.map((row) => row.id).toSet());
      final entries = result['entries'] as List;
      expect(entries, hasLength(4));
      expect(entries.map((row) => row['id']).toSet(), hasLength(4));
      expect(entries.map((row) => row['amount']), [12500, 12500, 5000, 149]);
      expect(entries.map((row) => row['investmentGroup']), [
        'reserve',
        'reserve',
        'portfolio',
        'reserve',
      ]);
      expect(entries.map((row) => row['investmentKind']), [
        'contribution',
        'contribution',
        'redemption',
        'yield',
      ]);
      expect(source['entries'], isEmpty);

      // Removing metadata simulates the same imports saved by an older version.
      final legacy = _ledger(
        entries.map((raw) {
          final entry = Map<String, dynamic>.from(raw as Map);
          entry.remove('accountGroup');
          entry.remove('investmentGroup');
          entry.remove('investmentKind');
          return entry;
        }).toList(),
      );
      final repeated = planStatementImport(
        rows,
        classifyLedgerInvestments(legacy),
        from: '2026-11-01',
        to: '2026-11-30',
      );
      expect(repeated.items.every((row) => row.kind == 'duplicate'), isTrue);
      expect(
        repeated.apply(repeated.items.map((row) => row.id).toSet())['entries'],
        hasLength(4),
      );
    },
  );

  test(
    'consumption totals and insights exclude reserve turnover and yields',
    () {
      final source = _ledger([
        _entry('salary', 'Salário', 'income', 300000),
        _entry(
          'market',
          'Mercado',
          'expense',
          30000,
          extra: {'category': 'Alimentação'},
        ),
        _entry('contribution', 'Aporte Caixinha', 'expense', 90000),
        _entry('redemption', 'Resgate da Caixinha', 'income', 85000),
        _entry('yield', 'Rendimento Caixinha', 'income', 123),
        _entry(
          'manual',
          'Movimento manual',
          'expense',
          20000,
          extra: {'accountGroup': 'investment', 'recurring': true},
        ),
      ]);
      final summary = monthSummary(source, '2026-11');
      expect(summary.income, 300000);
      expect(summary.cashIn, 300000);
      expect(summary.expenses, 30000);
      expect(summary.cashOut, 30000);
      expect(summary.categories, {'Alimentação': 30000});
      expect(movements(source, '2026-11'), hasLength(6));
      expect(
        insights(
          source,
          '2026-11',
        ).where((row) => row.kind == 'recurringCharge'),
        isEmpty,
      );
    },
  );

  test(
    'monthly recurrence overrides retain manual corrections and amounts',
    () {
      final source = classifyLedgerInvestments(
        _ledger([
          _entry(
            'recurring',
            'Aporte Caixinha',
            'expense',
            5000,
            extra: {
              'recurring': true,
              'overrides': {
                '2026-12': {
                  'investmentClassification': 'manual',
                  'accountGroup': 'general',
                  'category': 'Educação',
                  'amount': 7200,
                  'status': 'settled',
                },
              },
            },
          ),
        ]),
      );
      expect(monthSummary(source, '2026-11').expenses, 0);
      final december = monthSummary(source, '2026-12');
      expect(december.expenses, 7200);
      expect(december.cashOut, 7200);
      expect(december.categories, {'Educação': 7200});
      final occurrence = movements(source, '2026-12').single;
      expect(occurrence['id'], 'recurring@2026-12');
      expect(occurrence['sourceId'], 'recurring');
      expect(occurrence['date'], '2026-12-05');
      expect(isInvestmentEntry(occurrence), isFalse);
    },
  );
}
