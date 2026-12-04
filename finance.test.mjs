import assert from 'node:assert/strict';
import {
  availableLimit,
  firstStatement,
  monthOf,
  monthSummary,
  movements,
  parseMoney,
  shiftMonth,
  statementDates,
  statements,
} from './finance.mjs';

assert.equal(monthOf('2026-12-04'), '2026-12');
assert.equal(shiftMonth('2026-12', 1), '2027-01');
assert.equal(shiftMonth('2027-01', -1), '2026-12');
assert.equal(parseMoney('R$ 1.234,56'), 123456);
assert.equal(parseMoney('1,2'), 120);
assert.equal(parseMoney('1,999.50'), 199950);
assert.equal(parseMoney('1.234'), 123400);
assert.ok(Number.isNaN(parseMoney('1.2,50')));
assert.ok(Number.isNaN(parseMoney('100000000000000000')));
assert.ok(Number.isNaN(parseMoney('abc')));

const card = { id: 'c1', name: 'Principal', limit: 100000, closingDay: 20, dueDay: 5 };
assert.deepEqual(statementDates(card, '2027-01'), { closing: '2026-12-20', due: '2027-01-05' });
assert.equal(firstStatement(card, '2026-12-19'), '2027-01');
assert.equal(firstStatement(card, '2026-12-20'), '2027-02');
const otherCycle = { ...card, closingDay: 5, dueDay: 15 };
assert.equal(firstStatement(otherCycle, '2026-12-05'), '2027-01');

const state = {
  cards: [card],
  purchases: [
    { id: 'p1', cardId: 'c1', date: '2026-11-10', description: 'Fone', category: 'Eletrônicos', amount: 10001, count: 3 },
  ],
  payments: [
    { id: 'pay1', cardId: 'c1', month: '2026-12', date: '2026-12-30', amount: 3000 },
  ],
  entries: [
    { id: 'salary', kind: 'income', date: '2026-12-01', amount: 200000, status: 'settled' },
    { id: 'rent', kind: 'expense', date: '2026-12-02', amount: 80000, category: 'Moradia', status: 'settled' },
    { id: 'gym', kind: 'expense', date: '2026-11-15', amount: 5000, category: 'Saúde', status: 'pending', recurring: true, overrides: { '2026-12': { status: 'settled' } } },
  ],
};

const generated = statements(state);
assert.deepEqual(generated.map((item) => item.month), ['2026-12', '2027-01', '2027-02']);
assert.deepEqual(generated.map((item) => item.total), [3334, 3334, 3333]);
assert.equal(generated[0].remaining, 334);
assert.equal(generated[0].items[0].number, 1);
assert.equal(availableLimit(state, card), 92999);

const summary = monthSummary(state, '2026-12');
assert.equal(summary.income, 200000);
assert.equal(summary.expenses, 88334);
assert.equal(summary.cashIn, 200000);
assert.equal(summary.cashOut, 88000);
assert.equal(summary.categories['Eletrônicos'], 3334);
assert.equal(summary.categories.Moradia, 80000);
assert.equal(movements(state, '2026-12').find((entry) => entry.sourceId === 'gym').id, 'gym@2026-12');
assert.equal(movements(state, '2026-12').find((entry) => entry.sourceId === 'gym').status, 'settled');
assert.equal(movements(state, '2026-12').find((entry) => entry.sourceId === 'gym').occurrence, '2026-12');
assert.equal(movements({ entries: [{ id: 'bill', recurring: true, date: '2027-01-31', status: 'settled' }] }, '2027-02')[0].status, 'pending');
assert.equal(movements({ entries: [{ id: 'bill', recurring: true, date: '2027-01-31', status: 'settled' }] }, '2027-02')[0].date, '2027-02-28');
assert.equal(monthSummary({ entries: [{ kind: 'expense', date: '2026-12-01', category: '__proto__', amount: 100 }] }, '2026-12').categories.__proto__, 100);

console.log('finance.mjs tests passed');
