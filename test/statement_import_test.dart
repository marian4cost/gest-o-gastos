import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/statement_import.dart';
import 'package:gestao_gastos/statement_reader.dart';

StatementRow row(
  String date,
  String description,
  int cents, {
  String? externalId,
  String? accountKey,
  int line = 1,
}) => StatementRow(
  date: date,
  description: description,
  cents: cents,
  externalId: externalId,
  accountKey: accountKey,
  line: line,
);

Map<String, dynamic> emptyLedger({List<Map<String, dynamic>>? cards}) => {
  'entries': <dynamic>[],
  'cards': cards ?? <Map<String, dynamic>>[],
  'purchases': <dynamic>[],
  'payments': <dynamic>[],
};

void main() {
  group('planStatementImport account statements', () {
    test(
      'creates settled entries with signed type, useful category and local metadata',
      () {
        final source = emptyLedger();
        final plan = planStatementImport(
          [
            row(
              '2026-11-02',
              'Salário mensal',
              350000,
              externalId: 'in-1',
              accountKey: 'acct-a',
            ),
            row(
              '2026-11-03',
              'Supermercado Central',
              -4599,
              externalId: 'out-1',
              accountKey: 'acct-a',
            ),
          ],
          source,
          from: '2026-11-01',
          to: '2026-11-30',
        );

        expect(plan.items.map((item) => item.kind), ['income', 'expense']);
        expect(plan.items.map((item) => item.selectable), [true, true]);
        final imported = plan.apply(plan.items.map((item) => item.id).toSet());
        final entries = imported['entries'] as List;
        expect(entries, hasLength(2));
        expect(entries[0]['kind'], 'income');
        expect(entries[0]['amount'], 350000);
        expect(entries[0]['status'], 'settled');
        expect(entries[0]['statementAccountKey'], 'acct-a');
        expect(entries[1]['kind'], 'expense');
        expect(entries[1]['amount'], 4599);
        expect(entries[1]['category'], 'Alimentação');
        expect(
          source['entries'],
          isEmpty,
          reason: 'apply must not mutate its input',
        );
      },
    );

    test(
      'counts rows outside the period and apply honors the explicit selection',
      () {
        final plan = planStatementImport(
          [
            row('2026-10-31', 'Outside', -100),
            row('2026-11-01', 'Inside A', -200, externalId: 'a'),
            row('2026-11-30', 'Inside B', 300, externalId: 'b'),
            row('2026-12-01', 'Outside too', -400),
          ],
          emptyLedger(),
          from: '2026-11-01',
          to: '2026-11-30',
        );

        expect(plan.outsidePeriod, 2);
        expect(plan.items, hasLength(2));
        final imported = plan.apply({plan.items.first.id});
        expect((imported['entries'] as List).single['description'], 'Inside A');
      },
    );

    test('blocks likely credit card payments and own-account transfers', () {
      final plan = planStatementImport(
        [
          row('2026-11-05', 'Pagamento fatura cartão de crédito', -50000),
          row('2026-11-06', 'Transferência entre contas próprias', -12000),
        ],
        emptyLedger(),
        from: '2026-11-01',
        to: '2026-11-30',
      );

      expect(plan.items.every((item) => item.kind == 'review'), isTrue);
      expect(plan.items.every((item) => !item.selectable), isTrue);
      expect(plan.items.first.note, contains('Gastos → Cartão'));
      expect(plan.items.last.note, contains('transferência própria'));
      expect(
        plan.apply(plan.items.map((item) => item.id).toSet())['entries'],
        isEmpty,
      );
    });

    test(
      'is idempotent and detects manual duplicates without collapsing repeated source rows',
      () {
        final rows = [
          row('2026-11-10', 'Farmácia Boa Saúde', -2350, externalId: 'same-a'),
          row('2026-11-10', 'Farmácia Boa Saúde', -2350, externalId: 'same-b'),
        ];
        final manual = emptyLedger()
          ..['entries'] = [
            {
              'id': 'manual',
              'kind': 'expense',
              'date': '2026-11-10',
              'description': 'Farmácia Boa Saúde',
              'amount': 2350,
            },
          ];
        final initialPlan = planStatementImport(
          rows,
          manual,
          from: '2026-11-01',
          to: '2026-11-30',
        );
        expect(initialPlan.items.first.kind, 'duplicate');
        expect(initialPlan.items.first.selectable, isFalse);
        expect(
          initialPlan.items.last.selectable,
          isTrue,
          reason: 'a second identical source row is a legitimate occurrence',
        );

        final afterOneImport = initialPlan.apply({initialPlan.items.last.id});
        final repeated = planStatementImport(
          rows,
          afterOneImport,
          from: '2026-11-01',
          to: '2026-11-30',
        );
        expect(repeated.items.every((item) => !item.selectable), isTrue);
        final reapplied = repeated.apply(
          repeated.items.map((item) => item.id).toSet(),
        );
        expect(reapplied['entries'], hasLength(2));
      },
    );

    test(
      'does not conflate scoped accounts and asks for review on ambiguous manual matches',
      () {
        final source = emptyLedger()
          ..['entries'] = [
            {
              'id': 'manual',
              'kind': 'expense',
              'date': '2026-11-10',
              'description': 'Cafe',
              'amount': 500,
            },
            {
              'id': 'other-account',
              'kind': 'expense',
              'date': '2026-11-11',
              'description': 'Taxi',
              'amount': 1200,
              'statementAccountKey': 'acct-b',
            },
          ];
        final plan = planStatementImport(
          [
            row(
              '2026-11-10',
              'Cafe',
              -500,
              externalId: 'cafe',
              accountKey: 'acct-a',
            ),
            row(
              '2026-11-11',
              'Taxi',
              -1200,
              externalId: 'taxi',
              accountKey: 'acct-a',
            ),
          ],
          source,
          from: '2026-11-01',
          to: '2026-11-30',
        );

        expect(plan.items[0].kind, 'review');
        expect(plan.items[0].selectable, isFalse);
        expect(
          plan.items[1].selectable,
          isTrue,
          reason:
              'same transaction in another identified account is not a duplicate',
        );
      },
    );

    test(
      'stable transaction IDs and supplied account keys scope reimports',
      () {
        final r = row(
          '2026-11-12',
          'Conta de luz',
          -10000,
          externalId: 'tx-42',
          accountKey: 'acct-a',
        );
        final first = planStatementImport(
          [r],
          emptyLedger(),
          from: '2026-11-01',
          to: '2026-11-30',
        );
        final second = planStatementImport(
          [r],
          emptyLedger(),
          from: '2026-11-01',
          to: '2026-11-30',
        );
        expect(first.items.single.id, second.items.single.id);

        final otherAccount = planStatementImport(
          [
            row(
              '2026-11-12',
              'Conta de luz',
              -10000,
              externalId: 'tx-42',
              accountKey: 'acct-b',
            ),
          ],
          emptyLedger(),
          from: '2026-11-01',
          to: '2026-11-30',
        );
        expect(otherAccount.items.single.id, isNot(first.items.single.id));
      },
    );

    test(
      'CSV without account identity carries a conservative duplicate warning',
      () {
        final plan = planStatementImport(
          [row('2026-11-12', 'Pix recebido', 1000)],
          emptyLedger(),
          from: '2026-11-01',
          to: '2026-11-30',
        );
        expect(plan.items.single.selectable, isTrue);
        expect(plan.items.single.note, contains('sem conta identificada'));
      },
    );
  });

  group('planStatementImport card invoices', () {
    const card = {'id': 'card-1', 'name': 'Cartão principal'};
    test(
      'imports only the chosen charge sign as a one-off in the selected bill',
      () {
        final plan = planStatementImport(
          [
            row('2026-11-07', 'Restaurante', -4500, externalId: 'charge'),
            row(
              '2026-11-10',
              'Estorno restaurante',
              1000,
              externalId: 'refund',
            ),
          ],
          emptyLedger(cards: [card]),
          from: '2026-11-01',
          to: '2026-11-30',
          cardId: 'card-1',
          billMonth: '2026-11',
        );

        expect(plan.items.first.kind, 'purchase');
        expect(plan.items.first.selectable, isTrue);
        expect(plan.items.first.note, contains('avulsa'));
        expect(plan.items.last.kind, 'review');
        expect(plan.items.last.selectable, isFalse);
        final imported = plan.apply({plan.items.first.id});
        final purchase = (imported['purchases'] as List).single;
        expect(purchase['amount'], 4500);
        expect(purchase['count'], 1);
        expect(purchase['firstMonth'], '2026-11');
        expect(purchase['category'], 'Alimentação');
        expect(
          imported['entries'],
          isEmpty,
          reason: 'invoice charges must never become cash expenses too',
        );
      },
    );

    test(
      'supports positive-charge sources and blocks duplicate or installment purchases',
      () {
        final source = emptyLedger(cards: [card])
          ..['purchases'] = [
            {
              'id': 'manual',
              'cardId': 'card-1',
              'date': '2026-11-07',
              'description': 'Mercado',
              'amount': 8000,
              'count': 1,
              'firstMonth': '2026-11',
            },
            {
              'id': 'installment',
              'cardId': 'card-1',
              'date': '2026-11-08',
              'description': 'Celular',
              'amount': 120000,
              'count': 12,
              'firstMonth': '2026-11',
            },
          ];
        final plan = planStatementImport(
          [
            row('2026-11-07', 'Mercado', 8000, externalId: 'dupe'),
            row('2026-11-08', 'Celular', 10000, externalId: 'part'),
          ],
          source,
          from: '2026-11-01',
          to: '2026-11-30',
          cardId: 'card-1',
          billMonth: '2026-11',
          positiveCardCharges: true,
        );
        expect(plan.items.every((item) => item.kind == 'duplicate'), isTrue);
        expect(
          plan.apply(plan.items.map((item) => item.id).toSet())['purchases'],
          hasLength(2),
        );
      },
    );

    test(
      'keeps two identical legitimate invoice rows, then makes reimport idempotent',
      () {
        final rows = [
          row('2026-11-07', 'Café', -1200, externalId: 'charge-1'),
          row('2026-11-07', 'Café', -1200, externalId: 'charge-2'),
        ];
        final plan = planStatementImport(
          rows,
          emptyLedger(cards: [card]),
          from: '2026-11-01',
          to: '2026-11-30',
          cardId: 'card-1',
          billMonth: '2026-11',
        );
        expect(plan.items.map((item) => item.selectable), [true, true]);
        final saved = plan.apply(plan.items.map((item) => item.id).toSet());
        expect(saved['purchases'], hasLength(2));
        final again = planStatementImport(
          rows,
          saved,
          from: '2026-11-01',
          to: '2026-11-30',
          cardId: 'card-1',
          billMonth: '2026-11',
        );
        expect(again.items.every((item) => item.kind == 'duplicate'), isTrue);
      },
    );

    test(
      'manual duplicate detection is scoped to the selected card and bill',
      () {
        final source =
            emptyLedger(
                cards: [
                  card,
                  {'id': 'card-2', 'name': 'Other'},
                ],
              )
              ..['purchases'] = [
                {
                  'id': 'existing',
                  'cardId': 'card-2',
                  'date': '2026-11-07',
                  'description': 'Cinema',
                  'amount': 3000,
                  'count': 1,
                  'firstMonth': '2026-11',
                },
              ];
        final plan = planStatementImport(
          [row('2026-11-07', 'Cinema', -3000)],
          source,
          from: '2026-11-01',
          to: '2026-11-30',
          cardId: 'card-1',
          billMonth: '2026-11',
        );
        expect(plan.items.single.selectable, isTrue);
      },
    );
  });

  group('planStatementImport validation', () {
    test('rejects reversed, malformed, and impossible periods', () {
      for (final values in [
        ('2026-11-02', '2026-11-01'),
        ('2026-02-29', '2026-03-01'),
        ('2026-13-01', '2027-01-01'),
      ]) {
        expect(
          () => planStatementImport(
            [],
            emptyLedger(),
            from: values.$1,
            to: values.$2,
          ),
          throwsFormatException,
        );
      }
    });

    test(
      'rejects missing cards, malformed bill months and irrelevant invoice data',
      () {
        final ledger = emptyLedger(
          cards: [
            const {'id': 'card-1', 'name': 'Cartão'},
          ],
        );
        expect(
          () => planStatementImport(
            [],
            ledger,
            from: '2026-11-01',
            to: '2026-11-30',
            cardId: 'missing',
            billMonth: '2026-11',
          ),
          throwsFormatException,
        );
        expect(
          () => planStatementImport(
            [],
            ledger,
            from: '2026-11-01',
            to: '2026-11-30',
            cardId: 'card-1',
            billMonth: '2026-13',
          ),
          throwsFormatException,
        );
        expect(
          () => planStatementImport(
            [],
            ledger,
            from: '2026-11-01',
            to: '2026-11-30',
            billMonth: '2026-11',
          ),
          throwsFormatException,
        );
      },
    );

    test(
      'rejects malformed rows and does not silently lose zero invoice rows',
      () {
        expect(
          () => planStatementImport(
            [row('2026-02-30', 'Invalid date', -1)],
            emptyLedger(),
            from: '2026-02-01',
            to: '2026-02-28',
          ),
          throwsFormatException,
        );
        final plan = planStatementImport(
          [row('2026-02-02', 'Informational row', 0)],
          emptyLedger(
            cards: [
              const {'id': 'card-1', 'name': 'Cartão'},
            ],
          ),
          from: '2026-02-01',
          to: '2026-02-28',
          cardId: 'card-1',
          billMonth: '2026-02',
        );
        expect(plan.items.single.kind, 'review');
        expect(plan.items.single.selectable, isFalse);
      },
    );
  });
}
