import {
  availableLimit, firstStatement, monthOf, monthSummary, movements, parseMoney,
  shiftMonth, statements,
} from './finance.mjs';

const storageKey = 'gest-o-gastos-v1';
const currency = new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' });
const monthFormat = new Intl.DateTimeFormat('pt-BR', { month: 'long', year: 'numeric', timeZone: 'UTC' });
const dayFormat = new Intl.DateTimeFormat('pt-BR', { timeZone: 'UTC' });
const percent = new Intl.NumberFormat('pt-BR', { style: 'percent', maximumFractionDigits: 1 });
const titles = { visao: 'Visão mensal', lancamentos: 'Lançamentos', cartoes: 'Cartões e faturas' };
const defaultCategories = ['Moradia', 'Alimentação', 'Transporte', 'Lazer', 'Saúde', 'Educação', 'Aporte Ordinário / Investimentos', 'Outros'];
const monthInput = document.querySelector('#month');
const view = document.querySelector('#view');
const dialog = document.querySelector('#editor');
const form = document.querySelector('#editor-form');
const fields = document.querySelector('#fields');
const formError = document.querySelector('#form-error');
const notice = document.querySelector('#notice');
const emptyState = { entries: [], cards: [], purchases: [], payments: [] };
let state = emptyState;
let editor;
let page;
let month = today().slice(0, 7);

try {
  const stored = localStorage.getItem(storageKey);
  if (stored) {
    const parsed = JSON.parse(stored);
    if (!parsed || !Object.keys(emptyState).every(key => Array.isArray(parsed[key]))) {
      throw new Error('Formato inválido');
    }
    state = parsed;
  }
} catch {
  showNotice('Não foi possível abrir os dados salvos. A gravação está desativada para preservar o conteúdo existente.');
  document.body.dataset.storageError = 'true';
}

function today() {
  const now = new Date();
  const date = new Date(now.getTime() - now.getTimezoneOffset() * 60_000);
  return date.toISOString().slice(0, 10);
}

function esc(value) {
  return String(value ?? '').replace(/[&<>"']/g, char => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[char]);
}

const money = cents => currency.format(cents / 100);
const editMoney = cents => cents == null ? '' : (cents / 100).toFixed(2).replace('.', ',');
const monthLabel = value => monthFormat.format(new Date(value + '-01T00:00:00Z'));
const day = value => dayFormat.format(new Date(value + 'T00:00:00Z'));
const uid = () => globalThis.crypto.randomUUID?.() ?? Array.from(
  globalThis.crypto.getRandomValues(new Uint32Array(4)), number => number.toString(16).padStart(8, '0'),
).join('');

function save(change) {
  if (document.body.dataset.storageError) throw new Error('A gravação está desativada.');
  const next = structuredClone(state);
  change(next);
  try {
    localStorage.setItem(storageKey, JSON.stringify(next));
  } catch {
    throw new Error('Não foi possível salvar. Verifique o armazenamento deste navegador.');
  }
  state = next;
}

function showNotice(message) {
  notice.hidden = !message;
  notice.textContent = message;
}

function button(action, label, id = '', extra = '') {
  return `<button type="button" data-action="${action}" data-id="${esc(id)}" ${extra}>${esc(label)}</button>`;
}

function metric(label, value) {
  return `<div class="metric"><span>${label}</span><strong class="${value < 0 ? 'negative' : ''}">${money(value)}</strong></div>`;
}

const empty = message => `<p class="empty">${message}</p>`;

function line(label, detail, amount, actions = '') {
  return `<div class="row"><div><b>${esc(label)}</b><small>${esc(detail)}</small></div>
    <strong>${money(amount)}</strong>${actions ? `<div class="actions">${actions}</div>` : ''}</div>`;
}

function overview(bills) {
  const summary = monthSummary(state, month);
  const categories = Object.entries(summary.categories).sort((a, b) => b[1] - a[1]);
  const current = bills.filter(bill => bill.month === month);
  const open = current.reduce((sum, bill) => sum + bill.remaining, 0);
  const billed = current.reduce((sum, bill) => sum + bill.total, 0);
  const overdue = bills.filter(bill => bill.month < month && bill.due < today() && bill.remaining > 0);
  return `<section aria-label="Orçamento do mês">
      <div class="metrics">${metric('Saldo do mês', summary.income - summary.expenses)}
      ${metric('Receitas do mês', summary.income)}${metric('Despesas do mês', summary.expenses)}</div></section>
    <div class="grid">
      <section class="panel"><h2>Fluxo de caixa</h2>
      ${line('Entradas recebidas', 'Receitas com baixa no mês', summary.cashIn)}
      ${line('Saídas pagas', 'Despesas com baixa e pagamentos de fatura', summary.cashOut)}
      ${line('Movimento líquido', 'Entradas recebidas menos saídas pagas', summary.cashIn - summary.cashOut)}</section>
      <section class="panel"><h2>Cartão de crédito</h2>
      ${line('A pagar no mês', 'Saldo das faturas com vencimento no mês selecionado', open)}
      ${summary.income > 0 ? `<div class="row"><div><b>Comprometimento da receita</b><small>Total das faturas do mês em relação às receitas do mês</small></div><strong>${percent.format(billed / summary.income)}</strong></div>` : ''}
      ${overdue.length ? line('Em atraso de meses anteriores', 'Faturas de meses anteriores ainda em aberto', overdue.reduce((sum, bill) => sum + bill.remaining, 0)) : ''}
      <div class="row"><a href="#cartoes">Ver cartões e faturas →</a></div></section>
    </div>
    <section class="panel"><h2>Despesas por categoria</h2>
    ${categories.length ? categories.map(([name, amount]) =>
      `<div class="category"><div><span>${esc(name)}</span><strong>${money(amount)}</strong></div>
      <progress value="${amount}" max="${summary.expenses}" aria-label="${esc(name)}"></progress></div>`).join('') :
      empty('As categorias aparecem aqui depois do primeiro gasto.')}</section>`;
}

function entryRow(entry) {
  const status = entry.status === 'settled'
    ? (entry.kind === 'income' ? 'Recebido' : 'Pago') : 'Pendente';
  const detail = [day(entry.date), entry.type, entry.category, entry.method, entry.party, entry.recurring && 'Mensal', status].filter(Boolean).join(' · ');
  const source = entry.sourceId ?? entry.id;
  const original = state.entries.find(item => item.id === source);
  const actions = button('toggle-entry', entry.status === 'settled' ? 'Marcar pendente' : (entry.kind === 'income' ? 'Receber' : 'Marcar pago'), source);
  return line(entry.description, detail, entry.amount, actions + (original ? button('entry', 'Editar', original.id) : ''));
}

function entries() {
  const items = movements(state, month).sort((a, b) => b.date.localeCompare(a.date));
  return [
    ['income', 'Receitas', 'Nenhuma receita neste mês.'],
    ['expense', 'Despesas diretas', 'Nenhuma despesa direta neste mês.'],
  ].map(([kind, label, message]) => {
    const list = items.filter(entry => entry.kind === kind);
    return `<section class="panel"><h2>${label}</h2>${list.length ? list.map(entryRow).join('') : empty(message)}</section>`;
  }).join('');
}

function creditCard(card) {
  return `<article class="credit-card"><h3>${esc(card.name)}</h3>
    <small>Fecha dia ${card.closingDay} · Vence dia ${card.dueDay}</small>
    <div class="row"><div><b>${money(availableLimit(state, card))}</b><small>Limite disponível estimado de ${money(card.limit)}</small></div>
    ${button('card', 'Editar', card.id)}</div></article>`;
}

function billPanel(bill) {
  const id = bill.card.id + '/' + bill.month;
  const status = bill.remaining === 0 ? 'Paga' : bill.due < today() ? 'Vencida' :
    bill.paid > 0 ? 'Parcial' : bill.closing <= today() ? 'Fechada' : 'Aberta';
  const purchases = bill.items.map(({ purchase, number, amount }) =>
    line(purchase.description, `${day(purchase.date)} · ${purchase.category} · ${number}/${purchase.count} · Total da compra ${money(purchase.amount)}`,
      amount, button('purchase', 'Editar', purchase.id))).join('');
  const payments = state.payments.filter(item => item.cardId === bill.card.id && item.month === bill.month);
  return `<article class="panel"><div class="bill-heading"><div>
    <h3>${esc(bill.card.name)} · ${monthLabel(bill.month)}</h3>
    <small>Fecha em ${day(bill.closing)} · Vence em ${day(bill.due)}</small></div>
    <span class="tag ${status === 'Vencida' ? 'late' : ''}">${status}</span></div>
    ${line('Falta pagar', `Total ${money(bill.total)} · Pago ${money(bill.paid)}`, bill.remaining,
      bill.remaining > 0 ? button('payment', 'Registrar pagamento', id) : '')}
    <details><summary>Compras e parcelas (${bill.items.length})</summary>${purchases}</details>
    ${payments.length ? `<details><summary>Pagamentos (${payments.length})</summary>${payments.map(payment =>
      line('Pagamento de fatura', day(payment.date), payment.amount, button('delete-payment', 'Estornar registro', payment.id))).join('')}</details>` : ''}
    </article>`;
}

function cards(bills) {
  const visible = bills.filter(bill => bill.month === month);
  const pastDue = bills.filter(bill => bill.month < month && bill.due < today() && bill.remaining > 0);
  const commitments = bills.filter(bill => bill.month > month && bill.remaining > 0);
  return `<div class="section-head"><h2>Meus cartões</h2><div class="actions">
    ${button('card', '+ Cartão')}${button('purchase', '+ Compra no cartão', '', state.cards.length ? '' : 'disabled')}</div></div>
    ${state.cards.length ? `<div class="cards">${state.cards.map(creditCard).join('')}</div>` :
      `<div class="panel">${empty('Cadastre um cartão com limite, fechamento e vencimento para lançar compras.')}</div>`}
    <div class="section-head"><h2>Faturas do mês</h2></div>
    ${visible.length ? visible.map(billPanel).join('') : `<div class="panel">${empty('Nenhuma fatura neste mês.')}</div>`}
    ${pastDue.length ? `<div class="section-head"><h2>Faturas vencidas de outros meses</h2></div>${pastDue.map(billPanel).join('')}` : ''}
    ${commitments.length ? `<section class="panel"><h2>Faturas futuras</h2>${commitments.map(bill =>
      line(bill.card.name, monthLabel(bill.month), bill.remaining, button('go-month', 'Ver fatura', bill.month))).join('')}</section>` : ''}`;
}

function render() {
  const requested = location.hash.slice(1);
  page = Object.hasOwn(titles, requested) ? requested : 'visao';
  document.querySelector('#title').textContent = titles[page];
  document.querySelectorAll('nav a').forEach(link => {
    if (link.dataset.page === page) link.setAttribute('aria-current', 'page');
    else link.removeAttribute('aria-current');
  });
  monthInput.value = month;
  document.querySelector('[data-action="previous"]').disabled = month === monthInput.min;
  document.querySelector('[data-action="next"]').disabled = month === monthInput.max;
  const bills = statements(state);
  view.innerHTML = page === 'cartoes' ? cards(bills) : page === 'lancamentos' ? entries() : overview(bills);
}

function setMonth(value) {
  if (/^\d{4}-(0[1-9]|1[0-2])$/.test(value) && value >= monthInput.min && value <= monthInput.max) {
    month = value;
  }
  render();
}

function input(label, name, value = '', type = 'text', attributes = 'required') {
  return `<label>${label}<input type="${type}" name="${name}" value="${esc(value)}" ${attributes}></label>`;
}

function select(label, name, options, value) {
  return `<label>${label}<select name="${name}">${options.map(([key, text]) =>
    `<option value="${esc(key)}" ${key === value ? 'selected' : ''}>${esc(text)}</option>`).join('')}</select></label>`;
}

const dateAttrs = 'required min="1900-01-01" max="9988-12-31"';
const moneyAttrs = 'required inputmode="decimal" placeholder="0,00" maxlength="18"';
const defaultDate = () => month === monthOf(today()) ? today() : month + '-01';
const categoryField = value => `<label>Categoria<input name="category" maxlength="70" list="categories" value="${esc(value)}" required></label>
  <datalist id="categories">${defaultCategories.map(name => `<option value="${esc(name)}"></option>`).join('')}</datalist>`;

function entryFields(item) {
  return select('Movimento', 'kind', [['expense', 'Despesa direta'], ['income', 'Receita']], item.kind) +
    input('Data', 'date', item.date ?? defaultDate(), 'date', dateAttrs) +
    input('Descrição', 'description', item.description, 'text', 'required maxlength="120"') +
    input('Valor (R$)', 'amount', editMoney(item.amount), 'text', moneyAttrs) +
    input('Tipo', 'type', item.type, 'text', 'maxlength="70" placeholder="Salário, fixa, variável…"') +
    input('Modo', 'method', item.method, 'text', 'maxlength="70" placeholder="Pix, débito, dinheiro…"') +
    `<div id="party-field">${input('Fonte / pagador', 'party', item.party, 'text', 'maxlength="100"')}</div>
    <div id="category-field">${categoryField(item.category)}</div>
    <p id="credit-help" class="wide muted">Registre compras e pagamentos de fatura em Cartões e faturas.</p>` +
    select('Status', 'status', [['settled', 'Recebido ou pago'], ['pending', 'Pendente']], item.status ?? 'settled') +
    `<label class="check"><input type="checkbox" name="recurring" ${item.recurring ? 'checked' : ''}> Repetir mensalmente</label>` +
    (item.id ? `<div class="wide">${button('delete-entry', 'Excluir lançamento', item.id)}</div>` : '');
}

function cardFields(item) {
  return input('Nome do cartão', 'name', item.name, 'text', 'required maxlength="55"') +
    input('Limite total (R$)', 'limit', editMoney(item.limit), 'text', moneyAttrs) +
    input('Dia de fechamento', 'closingDay', item.closingDay ?? '', 'number', 'required min="1" max="31"') +
    input('Dia de vencimento', 'dueDay', item.dueDay ?? '', 'number', 'required min="1" max="31"') +
    '<p class="wide muted">Compras no dia do fechamento vão para a próxima fatura. Você pode ajustar a primeira fatura em cada compra.</p>' +
    (item.id && !state.purchases.some(purchase => purchase.cardId === item.id)
      ? `<div class="wide">${button('delete-card', 'Excluir cartão', item.id)}</div>` : '');
}

function purchaseFields(item) {
  return select('Cartão', 'cardId', state.cards.map(card => [card.id, card.name]), item.cardId) +
    input('Data da compra', 'date', item.date ?? defaultDate(), 'date', dateAttrs) +
    input('Descrição / estabelecimento', 'description', item.description, 'text', 'required maxlength="120"') +
    categoryField(item.category) + input('Valor total (R$)', 'amount', editMoney(item.amount), 'text', moneyAttrs) +
    input('Número de parcelas', 'count', item.count ?? 1, 'number', 'required min="1" max="120"') +
    input('Primeira fatura', 'firstMonth', item.firstMonth, 'month', 'required min="1900-01" max="9988-12"') +
    '<p class="wide muted">A primeira fatura é sugerida pelo fechamento. Ajuste o mês se a compra aparecer em outra fatura do banco.</p>' +
    (item.id ? `<div class="wide">${button('delete-purchase', 'Excluir compra', item.id)}</div>` : '');
}

function paymentFields(bill) {
  return `<p class="wide"><b>${esc(bill.card.name)} · ${monthLabel(bill.month)}</b><br>Saldo a pagar de ${money(bill.remaining)}</p>` +
    input('Data do pagamento', 'date', today(), 'date', dateAttrs) +
    input('Valor pago (R$)', 'amount', editMoney(bill.remaining), 'text', moneyAttrs);
}

function syncEntryFields() {
  const income = form.elements.kind.value === 'income';
  fields.querySelector('#party-field').hidden = !income;
  fields.querySelector('#category-field').hidden = income;
  fields.querySelector('#credit-help').hidden = income;
  form.elements.category.required = !income;
}

function suggestFirstMonth() {
  const date = form.elements.date;
  const card = state.cards.find(item => item.id === form.elements.cardId.value);
  if (card && date.validity.valid && date.value) form.elements.firstMonth.value = firstStatement(card, date.value);
}

function openEditor(kind, id) {
  const collection = { entry: state.entries, card: state.cards, purchase: state.purchases };
  let item = collection[kind]?.find(record => record.id === id) ?? {};
  if (kind === 'payment') {
    item = statements(state).find(bill => bill.card.id + '/' + bill.month === id);
    if (!item || !item.remaining) return;
  }
  editor = { kind, item };
  const labels = { entry: 'lançamento', card: 'cartão', purchase: 'compra no cartão' };
  const prefix = item.id ? 'Editar' : 'Cadastrar';
  document.querySelector('#editor-title').textContent = kind === 'payment' ? 'Registrar pagamento da fatura' : `${prefix} ${labels[kind]}`;
  fields.innerHTML = { entry: entryFields, card: cardFields, purchase: purchaseFields, payment: paymentFields }[kind](item);
  formError.hidden = true;
  if (kind === 'entry') syncEntryFields();
  if (kind === 'purchase' && !item.id) suggestFirstMonth();
  dialog.showModal();
}

function upsert(list, item) {
  const index = list.findIndex(record => record.id === item.id);
  if (index < 0) list.push(item);
  else list[index] = item;
}

function checkBalances(next) {
  if (statements(next).some(bill => bill.paid > bill.total)) {
    throw new Error('A alteração deixaria uma fatura com pagamento maior que o total. Revise os pagamentos registrados.');
  }
}

function amountFrom(value) {
  const amount = parseMoney(value);
  if (!(amount > 0)) throw new Error('Informe um valor válido acima de R$ 0,00.');
  return amount;
}

function requiredText(value, label) {
  if (!value) throw new Error(`Preencha ${label}.`);
  return value;
}

form.addEventListener('submit', event => {
  event.preventDefault();
  const values = Object.fromEntries([...new FormData(form)].map(([key, value]) => [key, value.trim()]));
  const { item, kind } = editor;
  const id = item.id ?? uid();
  try {
    save(next => {
      if (kind === 'entry') {
        const { kind, date, description, type, method, party, category, status } = values;
        const recurring = Boolean(values.recurring);
        upsert(next.entries, { id, kind, date, description: requiredText(description, 'a descrição'),
          type, method, party: kind === 'income' ? party : '', status, recurring,
          category: kind === 'expense' ? requiredText(category, 'a categoria') : '',
          overrides: recurring && item.date === date ? item.overrides : undefined, amount: amountFrom(values.amount) });
      } else if (kind === 'card') {
        upsert(next.cards, { id, name: requiredText(values.name, 'o nome do cartão'), limit: amountFrom(values.limit),
          closingDay: Number(values.closingDay), dueDay: Number(values.dueDay) });
      } else if (kind === 'purchase') {
        const { cardId, date, description, category, firstMonth } = values;
        const amount = amountFrom(values.amount);
        const count = Number(values.count);
        if (firstMonth < monthOf(date)) throw new Error('A primeira fatura deve ser do mês da compra ou posterior.');
        if (count > amount) throw new Error('Cada parcela precisa ter pelo menos R$ 0,01.');
        upsert(next.purchases, { id, cardId, date, description: requiredText(description, 'a descrição'),
          category: requiredText(category, 'a categoria'), amount, count, firstMonth });
        checkBalances(next);
      } else {
        const amount = amountFrom(values.amount);
        if (values.date > today()) throw new Error('Use a data em que o pagamento foi realizado.');
        if (amount > item.remaining) throw new Error('O pagamento não pode superar o saldo desta fatura.');
        next.payments.push({ id, cardId: item.card.id, month: item.month, date: values.date, amount });
        checkBalances(next);
      }
    });
    dialog.close();
    showNotice(kind === 'payment' ? 'Pagamento registrado.' : 'Alteração salva.');
    if (kind === 'purchase') {
      location.hash = 'cartoes';
      setMonth(values.firstMonth);
    } else if (kind === 'entry') {
      location.hash = 'lancamentos';
      setMonth(monthOf(values.date));
    } else render();
  } catch (error) {
    formError.hidden = false;
    formError.textContent = error.message;
  }
});

form.addEventListener('change', event => {
  if (editor.kind === 'entry' && event.target.name === 'kind') syncEntryFields();
  if (editor.kind === 'purchase' && ['cardId', 'date'].includes(event.target.name)) suggestFirstMonth();
});

const deleteKinds = {
  'delete-entry': ['entries', 'Excluir este lançamento e, se mensal, todas as suas ocorrências?'],
  'delete-card': ['cards', 'Excluir este cartão?'],
  'delete-purchase': ['purchases', 'Excluir esta compra e todas as suas parcelas?'],
  'delete-payment': ['payments', 'Estornar o registro deste pagamento?'],
};

document.addEventListener('click', event => {
  const target = event.target.closest('button[data-action]');
  if (!target) return;
  const { action, id } = target.dataset;
  if (action === 'close') dialog.close();
  else if (['entry', 'card', 'purchase', 'payment'].includes(action)) openEditor(action, id);
  else if (action === 'previous') setMonth(shiftMonth(month, -1));
  else if (action === 'next') setMonth(shiftMonth(month, 1));
  else if (action === 'go-month') setMonth(id);
  else if (action === 'toggle-entry') {
    try {
      save(next => {
        const entry = next.entries.find(item => item.id === id);
        const current = movements(next, month).find(item => (item.sourceId ?? item.id) === id);
        const status = current.status === 'settled' ? 'pending' : 'settled';
        if (month === monthOf(entry.date)) entry.status = status;
        else entry.overrides = { ...entry.overrides, [month]: { status } };
      });
      showNotice('Status atualizado.');
      render();
    } catch (error) {
      showNotice(error.message);
    }
  } else if (Object.hasOwn(deleteKinds, action)) {
    const [key, question] = deleteKinds[action];
    if (!confirm(question)) return;
    try {
      save(next => {
        next[key] = next[key].filter(item => item.id !== id);
        checkBalances(next);
      });
      if (dialog.open) dialog.close();
      showNotice('Registro removido.');
      render();
    } catch (error) {
      if (dialog.open) {
        formError.hidden = false;
        formError.textContent = error.message;
      } else showNotice(error.message);
    }
  }
});

monthInput.addEventListener('change', () => setMonth(monthInput.value));
window.addEventListener('hashchange', render);
window.addEventListener('storage', event => {
  if (event.key === storageKey || event.key === null) location.reload();
});
render();
