# Gestão de gastos

App de finanças pessoais em reais para acompanhar receitas, despesas diretas, parcelas e faturas de cartão.

## Como abrir

Na pasta do repositório, inicie um servidor local com Python 3.

```bash
python3 -m http.server 8765 --bind 127.0.0.1
```

Abra [localhost na porta 8765](http://127.0.0.1:8765). O app usa HTML, CSS e JavaScript sem dependências de instalação. Os dados ficam no armazenamento do navegador, vinculados ao endereço usado. Limpar os dados do site remove os registros. Esta versão não sincroniza entre dispositivos nem importa lançamentos da planilha.

## Como lançar

- **Receitas e despesas diretas.** Registre data, descrição, valor, tipo e modo. Receitas têm fonte ou pagador; despesas diretas têm categoria. Use o status para marcar o que foi recebido ou pago. Lançamentos mensais geram ocorrências futuras pendentes, com baixa individual. Para valores liquidados, use a data efetiva do recebimento ou pagamento para que entrem no caixa daquele mês.
- **Compras no cartão.** Cadastre o cartão com limite, dia de fechamento e dia de vencimento. Registre data, descrição ou estabelecimento, categoria, valor total e número de parcelas. Confira a primeira fatura sugerida pelo app. O mês da fatura é o mês de vencimento.
- **Faturas.** Veja o total, as parcelas e quanto falta pagar. Use **Registrar pagamento** para dar baixa total ou parcial pelo valor e pela data reais. Se precisar corrigir um pagamento, abra a lista de pagamentos da fatura e estorne o registro.
- **Visão mensal.** O orçamento reúne os lançamentos e as parcelas do mês. O caixa reúne os lançamentos com baixa e os pagamentos de fatura pela data registrada. O limite estimado considera o saldo de todas as faturas, inclusive parcelas futuras.

O cálculo inicial considera que compras no dia do fechamento entram na próxima fatura. Em meses curtos, os dias de fechamento e vencimento ficam limitados ao último dia disponível. Se sua operadora atribuir a compra a outro ciclo, ajuste a primeira fatura ao cadastrar a compra. O app registra pagamentos informados manualmente. Juros, rotativo e parcelamento da própria fatura ficam fora do escopo atual.

## Referências

- [Mobills — compras parceladas](https://ajuda.mobills.com.br/artigo/44243003508123-como-criar-uma-transacao-parcelada-no-cartao-de-credito-manu.html) inspirou o cadastro único da compra e a distribuição das parcelas.
- [Nubank — vencimento e fechamento](https://blog.nubank.com.br/data-de-vencimento-data-fechamento-cartao-de-credito/) orientou a distinção entre as duas datas.
- [Actual Budget — cartões de crédito](https://actualbudget.org/docs/budgeting/credit-cards/) inspirou a distinção entre a despesa da compra e a movimentação de caixa ao pagar a fatura.
- [Banco Central — cartão de crédito](https://www.bcb.gov.br/meubc/faqs/s/cartao) descreve o parcelamento da fatura como uma operação de crédito sobre o saldo.

## Testes

```bash
node --test finance.test.mjs
```
