const dateString = (date) => {
  if (date instanceof Date) {
    const year = date.getFullYear();
    const month = String(date.getMonth() + 1).padStart(2, '0');
    const day = String(date.getDate()).padStart(2, '0');
    return `${year}-${month}-${day}`;
  }
  return String(date ?? '').slice(0, 10);
};

export function monthOf(date) {
  return dateString(date).slice(0, 7);
}

export function shiftMonth(month, amount) {
  const [year, monthNumber] = String(month).slice(0, 7).split('-').map(Number);
  const shifted = new Date(Date.UTC(year, monthNumber - 1 + amount, 1));
  return `${shifted.getUTCFullYear()}-${String(shifted.getUTCMonth() + 1).padStart(2, '0')}`;
}

export function parseMoney(input) {
  let value = String(input ?? '').trim().replace(/^R\$\s*/i, '');
  if (/^[+-]?\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?$/.test(value)) {
    value = value.replaceAll('.', '');
  } else if (/^[+-]?\d{1,3}(?:,\d{3})+\.\d{1,2}$/.test(value)) {
    value = value.replaceAll(',', '');
  }
  const [, sign, whole, fraction = ''] = /^([+-]?)(\d+)(?:[.,](\d{1,2}))?$/.exec(value) ?? [];
  if (whole === undefined) return NaN;
  const cents = Number(whole) * 100 + Number(fraction.padEnd(2, '0'));
  return Number.isSafeInteger(cents) ? (sign === '-' ? -cents : cents) : NaN;
}

function dayInMonth(month, day) {
  const [year, monthNumber] = month.split('-').map(Number);
  const lastDay = new Date(Date.UTC(year, monthNumber, 0)).getUTCDate();
  return `${month}-${String(Math.min(Math.max(Number(day) || 1, 1), lastDay)).padStart(2, '0')}`;
}

export function statementDates(card, month) {
  const dueMonth = String(month).slice(0, 7);
  const closingMonth = Number(card.closingDay) >= Number(card.dueDay)
    ? shiftMonth(dueMonth, -1)
    : dueMonth;
  return {
    closing: dayInMonth(closingMonth, card.closingDay),
    due: dayInMonth(dueMonth, card.dueDay),
  };
}

export function firstStatement(card, date) {
  let month = monthOf(date);
  if (Number(card.closingDay) >= Number(card.dueDay)) {
    month = shiftMonth(month, 1);
  }
  if (dateString(date) >= statementDates(card, month).closing) {
    month = shiftMonth(month, 1);
  }
  return month;
}

function installmentAmount(total, count, number) {
  const quotient = Math.floor(total / count);
  const remainder = total - quotient * count;
  return quotient + (number <= remainder ? 1 : 0);
}

function installmentMonth(purchase, number, card) {
  const start = purchase.firstMonth || firstStatement(card, purchase.date);
  return shiftMonth(start, number - 1);
}

export function statements(state) {
  const grouped = new Map();
  const get = (card, month) => {
    const key = `${card.id}:${month}`;
    if (!grouped.has(key)) {
      grouped.set(key, {
        card,
        month,
        ...statementDates(card, month),
        items: [],
        total: 0,
        paid: 0,
        remaining: 0,
      });
    }
    return grouped.get(key);
  };

  for (const purchase of state.purchases ?? []) {
    const card = (state.cards ?? []).find((item) => item.id === purchase.cardId);
    const count = Math.max(1, Math.trunc(Number(purchase.count) || 1));
    if (!card) continue;
    for (let number = 1; number <= count; number += 1) {
      const month = installmentMonth(purchase, number, card);
      const amount = installmentAmount(Number(purchase.amount) || 0, count, number);
      const statement = get(card, month);
      statement.items.push({ purchase, number, amount });
      statement.total += amount;
    }
  }

  for (const payment of state.payments ?? []) {
    const card = (state.cards ?? []).find((item) => item.id === payment.cardId);
    if (card) get(card, payment.month).paid += Number(payment.amount) || 0;
  }

  return [...grouped.values()]
    .map((statement) => ({ ...statement, remaining: Math.max(0, statement.total - statement.paid) }))
    .sort((left, right) => left.month.localeCompare(right.month) || left.card.name.localeCompare(right.card.name));
}

export function movements(state, month) {
  const target = String(month).slice(0, 7);
  const results = [];
  for (const entry of state.entries ?? []) {
    const startMonth = monthOf(entry.date);
    if (entry.recurring) {
      if (target < startMonth) continue;
      const day = dateString(entry.date).slice(8, 10);
      const occurrence = target;
      const override = entry.overrides?.[occurrence] ?? {};
      results.push({
        ...entry,
        status: occurrence === startMonth ? entry.status : 'pending',
        ...override,
        id: `${entry.id}@${occurrence}`,
        sourceId: entry.id,
        occurrence,
        date: dayInMonth(occurrence, day),
        occurrenceMonth: occurrence,
      });
    } else if (startMonth === target) {
      results.push({ ...entry, sourceId: entry.id, occurrence: target, occurrenceMonth: target });
    }
  }
  return results;
}

export function monthSummary(state, month) {
  const direct = movements(state, month);
  const invoiceItems = statements(state)
    .filter((statement) => statement.month === month)
    .flatMap((statement) => statement.items);
  const income = direct.filter((entry) => entry.kind === 'income').reduce((sum, entry) => sum + (Number(entry.amount) || 0), 0);
  const directExpenses = direct.filter((entry) => entry.kind === 'expense');
  const expenses = directExpenses.reduce((sum, entry) => sum + (Number(entry.amount) || 0), 0)
    + invoiceItems.reduce((sum, item) => sum + item.amount, 0);
  const cashIn = direct.filter((entry) => entry.kind === 'income' && entry.status === 'settled')
    .reduce((sum, entry) => sum + (Number(entry.amount) || 0), 0);
  const cashOut = directExpenses.filter((entry) => entry.status === 'settled')
    .reduce((sum, entry) => sum + (Number(entry.amount) || 0), 0)
    + (state.payments ?? []).filter((payment) => monthOf(payment.date) === month)
      .reduce((sum, payment) => sum + (Number(payment.amount) || 0), 0);
  const categories = new Map();
  for (const entry of directExpenses) {
    const category = entry.category || 'Sem categoria';
    categories.set(category, (categories.get(category) ?? 0) + (Number(entry.amount) || 0));
  }
  for (const item of invoiceItems) {
    const category = item.purchase.category || 'Sem categoria';
    categories.set(category, (categories.get(category) ?? 0) + item.amount);
  }
  return { income, expenses, cashIn, cashOut, categories: Object.fromEntries(categories) };
}

export function availableLimit(state, card) {
  const selected = typeof card === 'string'
    ? (state.cards ?? []).find((item) => item.id === card)
    : card;
  if (!selected) return 0;
  const outstanding = statements(state)
    .filter((statement) => statement.card.id === selected.id)
    .reduce((sum, statement) => sum + statement.remaining, 0);
  return Math.max(0, (Number(selected.limit) || 0) - outstanding);
}
