// Synthetic layout reference; never copy personal statements into fixtures.
const nubankInvoiceFixture = r'''
Nubank
Data de vencimento: 25 JAN 2027
FATURA 25 JAN 2027 EMISSÃO E ENVIO 18 JAN 2027
RESUMO DA FATURA ATUAL
Fatura anterior R$ 100,00
Pagamento recebido −R$ 100,00
Total de compras de todos os cartões, 18 DEZ a 18 JAN R$ 150,00
Outros lançamentos R$ 10,00
Total a pagar R$ 160,00
PRÓXIMAS FATURAS
Fechamento da próxima fatura 18 FEV 2027
Saldo em aberto total R$ 999,00
TRANSAÇÕES DE 18 DEZ A 18 JAN
Pessoa Fictícia R$ 30,00
27 DEZ •••• 1111 Mercado fictício - Parcela 2/3 R$ 30,00
Pagamentos e Financiamentos R$ 30,00
29 DEZ Pagamento em 29 DEZ −R$ 100,00
28 DEZ Limite convertido em saldo na sua conta do Nubank R$ 110,00
Total a pagar: R$ 110,00 (valor da transação de R$ 100,00 + R$ 1,00 de IOF +
R$ 9,00 de juros).
FATURA 25 JAN 2027 EMISSÃO E ENVIO 18 JAN 2027
TRANSAÇÕES DE 18 DEZ A 18 JAN
30 DEZ Ana Pessoa Fictícia - Parcela 1/2 R$ 20,00
Total a pagar: R$ 40,00 (valor da transação de R$ 38,00 + R$ 1,00 de IOF +
R$ 1,00 de juros) divididos em 2 parcelas de R$ 20,00.
Em cumprimento à regulamentação do Banco Central
01 FEV Oferta de parcelamento R$ 500,00
''';
