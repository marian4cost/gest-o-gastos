import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/brokerage_notes.dart';

const _summary = BrokerageNoteDraft(
  institution: 'Banco Exemplo',
  operationDate: '2028-02-14',
  settlementDate: '2028-02-16',
  settlementCents: -4321,
  papers: ['ABCD3', 'WXYZ11F'],
);

Map<String, dynamic> _ledger() => {
  'entries': [
    {'id': 'entry', 'amount': 12345},
  ],
  'purchases': [
    {'id': 'purchase', 'amount': 67890},
  ],
  'investmentAssets': [
    {'id': 'position', 'quantityMicros': 7654321},
  ],
  'investmentCaptures': [
    {'id': 'capture', 'currentValueCents': 90000},
  ],
  'investmentEvents': [
    {'id': 'event', 'kind': 'manual'},
  ],
  'futureCollection': {
    'key': ['preserved'],
  },
};

void main() {
  test('reads juxtaposed labels and dates, preserving sign and truncation', () {
    final notes = readBrokerageNotes('''
Notas de corretagem
Pesquise: Ex. ZZZZ99
Ações Aluguéis
Segunda - 14/02/2028
Bovespa
Valor da Liquidação Papéis
-R\$ 43,21 ABCD3, WXYZ11F, QRS...
Data da Operação Data da Liquidação
14/02/2028 16/02/2028
Detalhes
''', institution: 'Banco Exemplo');
    final draft = notes.single;
    expect(draft.institution, 'Banco Exemplo');
    expect(draft.type, 'summary');
    expect(draft.operationDate, '2028-02-14');
    expect(draft.settlementDate, '2028-02-16');
    expect(draft.settlementCents, -4321);
    expect(draft.papers, ['ABCD3', 'WXYZ11F']);
    expect(draft.partial, isTrue);
    expect(draft.errors, isEmpty);
  });

  test(
    'reads uppercase OCR columns, reordered fields and signs after currency',
    () {
      final draft = readBrokerageNotes('''
BOVESPA
PAPÉIS
EFGH4 XYZW12F
DATA DA LIQUIDAÇÃO DATA DA OPERAÇÃO
18/03/2028 16/03/2028
VALOR DA LIQUIDAÇÃO
R\$ −7.654,32
''', institution: 'Exemplo').single;
      expect(draft.operationDate, '2028-03-16');
      expect(draft.settlementDate, '2028-03-18');
      expect(draft.settlementCents, -765432);
      expect(draft.papers, ['EFGH4', 'XYZW12F']);
      expect(draft.partial, isFalse);
      expect(draft.errors, isEmpty);
    },
  );

  test(
    'accepts same-line date values before labels and sequential columns',
    () {
      final notes = readBrokerageNotes('''
Bovespa
Valor da Liquidação +12,34
Papéis ABCD3
14/02/2028 Data da Operação 16/02/2028 Data da Liquidação
Detalhes
Bovespa
Valor da Liquidação
-25,00
Data da Operação
21/02/2028
Papéis
IJKL5F
Data da Liquidação
23/02/2028
''', institution: 'Exemplo');
      expect(notes, hasLength(2));
      expect(notes[0].operationDate, '2028-02-14');
      expect(notes[0].settlementDate, '2028-02-16');
      expect(notes[0].settlementCents, 1234);
      expect(notes[1].operationDate, '2028-02-21');
      expect(notes[1].settlementDate, '2028-02-23');
      expect(notes[1].settlementCents, -2500);
      expect(notes.every((note) => note.errors.isEmpty), isTrue);
    },
  );

  test('zero rental is valid and does not invent an operation date', () {
    final draft = readBrokerageNotes('''
Segunda - 07/04/2028
Aluguel
Valor da Liquidação Papéis
+R\$ 0,00 MNOP34
Data da Liquidação
07/04/2028
''', institution: 'Exemplo').single;
    expect(draft.type, 'rental');
    expect(draft.operationDate, isNull);
    expect(draft.settlementDate, '2028-04-07');
    expect(draft.settlementCents, 0);
    expect(draft.partial, isFalse);
    expect(draft.errors, isEmpty);
    final saved = saveBrokerageNotes(_ledger(), [draft], reviewed: true);
    final record = (saved['investmentNotes'] as List).single as Map;
    expect(record['settlementCents'], 0);
    expect(record['operationDate'], isNull);
  });

  test(
    'reads values emitted before complete label rows without guessing dates',
    () {
      final draft = readBrokerageNotes('''
Bovespa
-R\$ 87,65 ABCD3F, WXYZ11
Valor da Liquidação Papéis
10/07/2028 12/07/2028
Data da Operação Data da Liquidação
''', institution: 'Exemplo').single;
      expect(draft.settlementCents, -8765);
      expect(draft.papers, ['ABCD3F', 'WXYZ11']);
      expect(draft.operationDate, '2028-07-10');
      expect(draft.settlementDate, '2028-07-12');
      expect(draft.errors, isEmpty);
    },
  );

  test(
    'never borrows the next card day heading to fill an incomplete date',
    () {
      final drafts = readBrokerageNotes('''
Bovespa
Valor da Liquidação -R\$ 19,87
Papéis ABCD3
Data da Operação 01/08/2028
Data da Liquidação
Quarta-feira - 09/08/2028
Bovespa
Valor da Liquidação +R\$ 28,76
Papéis WXYZ11
Data da Operação 09/08/2028
Data da Liquidação 11/08/2028
''', institution: 'Exemplo');
      expect(drafts, hasLength(2));
      expect(drafts[0].settlementDate, isNull);
      expect(drafts[0].partial, isTrue);
      expect(drafts[0].errors, isNotEmpty);
      expect(drafts[1].settlementDate, '2028-08-11');
      expect(drafts[1].errors, isEmpty);
    },
  );

  test(
    'malformed cards stay visible as drafts and cannot be silently saved',
    () {
      final drafts = readBrokerageNotes('''
Bovespa
Valor da Liquidação indisponível
Papéis ABC...
Data da Operação 31/02/2028
Data da Liquidação
Detalhes
Aluguel
Papéis QRST3
Data da Liquidação 08/05/2028
''', institution: 'Exemplo');
      expect(drafts, hasLength(2));
      expect(drafts[0].papers, isEmpty);
      expect(drafts[0].operationDate, '2028-02-31');
      expect(drafts[0].settlementDate, isNull);
      expect(drafts[0].settlementCents, isNull);
      expect(drafts.every((draft) => draft.errors.isNotEmpty), isTrue);
      expect(drafts.every((draft) => draft.partial), isTrue);
      final source = _ledger();
      final original = jsonEncode(source);
      expect(
        () => saveBrokerageNotes(source, drafts, reviewed: true),
        throwsFormatException,
      );
      expect(jsonEncode(source), original);
      expect(
        () => readBrokerageNotes(
          'Texto sem resumos reconhecíveis',
          institution: 'Exemplo',
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'ambiguous settlement values require correction and errors reveal no values',
    () {
      final draft = readBrokerageNotes('''
Bovespa
Valor da Liquidação -R\$ 31,29 -R\$ 32,19
Papéis UVWX4
Data da Operação 12/06/2028
Data da Liquidação 14/06/2028
''', institution: 'Exemplo').single;
      expect(draft.settlementCents, isNull);
      expect(draft.errors.join(' '), isNot(contains('31,29')));
      expect(draft.errors.join(' '), isNot(contains('32,19')));
      final corrected = draft.copyWith(settlementCents: -3129);
      expect(corrected.errors, isEmpty);
      expect(corrected.copyWith(settlementDate: null).errors, isNotEmpty);
      expect(corrected.copyWith(operationDate: null).operationDate, isNull);
      expect(corrected.copyWith(settlementCents: null).settlementCents, isNull);
    },
  );

  test('saves isolated summaries with normalized idempotent identity', () {
    final source = _ledger();
    final original = jsonEncode(source);
    expect(
      () => saveBrokerageNotes(source, [_summary], reviewed: false),
      throwsFormatException,
    );
    final saved = saveBrokerageNotes(source, [_summary], reviewed: true);
    expect(jsonEncode(source), original);
    final record = (saved['investmentNotes'] as List).single as Map;
    expect(record['id'], startsWith('brokerage-'));
    expect(record['operationDate'], '2028-02-14');
    expect(record['settlementCents'], -4321);
    expect(DateTime.tryParse(record['recordedAt'] as String), isNotNull);
    expect(record.keys.toSet(), {
      'id',
      'institution',
      'operationDate',
      'settlementDate',
      'settlementCents',
      'papers',
      'partial',
      'type',
      'recordedAt',
    });
    for (final key in source.keys) {
      expect(saved[key], source[key], reason: '$key must remain intact');
      expect(
        identical(saved[key], source[key]),
        isFalse,
        reason: '$key must be cloned',
      );
    }
    final repeated = saveBrokerageNotes(saved, [
      _summary.copyWith(
        institution: '  BANCO   EXEMPLO ',
        papers: ['wxyz11f', 'abcd3', 'ABCD3'],
        partial: true,
      ),
      _summary,
    ], reviewed: true);
    expect(repeated['investmentNotes'], saved['investmentNotes']);
    expect(repeated['entries'], source['entries']);
    expect(repeated['investmentAssets'], source['investmentAssets']);
  });

  test(
    'validates all drafts before saving and preserves unknown existing notes',
    () {
      final source = _ledger()
        ..['investmentNotes'] = [
          {
            'id': 'legacy-note',
            'unknown': {'retained': true},
          },
        ];
      expect(
        () => saveBrokerageNotes(source, [
          _summary,
          _summary.copyWith(settlementDate: '2028-02-13'),
        ], reviewed: true),
        throwsFormatException,
      );
      expect((source['investmentNotes'] as List), hasLength(1));
      final saved = saveBrokerageNotes(source, [_summary], reviewed: true);
      expect(saved['investmentNotes'], hasLength(2));
      expect(
        (saved['investmentNotes'] as List).first,
        (source['investmentNotes'] as List).first,
      );
      expect(
        () => saveBrokerageNotes(
          {'investmentNotes': {}},
          [_summary],
          reviewed: true,
        ),
        throwsFormatException,
      );
      expect(
        () => saveBrokerageNotes(source, [], reviewed: true),
        throwsFormatException,
      );
    },
  );
}
