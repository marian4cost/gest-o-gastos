# Gestão de gastos

App Flutter para Android que reúne receitas, despesas diretas, cartões e faturas. Os dados desta versão ficam no próprio aparelho.

## Importar planilha

1. No Google Planilhas, baixe uma cópia pelo menu **Arquivo → Fazer download → Microsoft Excel (.xlsx)**.
2. No app, toque no ícone **Importar planilha** e escolha o XLSX.
3. Na prévia, confira o valor total da compra, o cronograma das parcelas e o destino dos pagamentos. Desmarque os itens que deseja deixar de fora.
4. Os registros são salvos quando você toca em **Confirmar importação**. Configure o fechamento e vencimento dos cartões importados em **Cartões** quando os dias não estiverem na planilha.

A importação lê as abas de meses e a área de cartões. Abas de modelo, investimentos e proventos ficam fora. O importador trata as linhas 1/N como partes de uma única compra quando o valor, a numeração e o mês são compatíveis. Compras em parcelas entram no orçamento pelo vencimento. Pagamentos identificados com fatura compatível entram apenas no caixa, na data informada. Linhas sem evidência suficiente aparecem na prévia com o motivo pelo qual ficaram de fora.

## Acompanhar gastos

- **Resumo** apresenta orçamento, caixa e categorias do mês.
- **Lançamentos** reúne receitas e despesas diretas, inclusive recorrências com baixa por ocorrência.
- **Cartões** reúne compras parceladas, próxima fatura, saldo em aberto e pagamentos parciais.
- **Análise** mostra maiores categorias, variações mensais quando há base para comparar, cobranças repetidas e compromissos futuros. A classificação local usa regras para descrições reconhecidas.

O app trabalha com lançamentos inseridos ou importados. A versão web anterior mantinha seus dados no navegador e o Android usa um armazenamento separado. A conexão bancária está descrita como [proposta de integração Open Finance](docs/open-finance.md).

## Desenvolvimento Android

```bash
flutter pub get
flutter analyze
flutter test
flutter run -d <dispositivo>
```

Para verificar o Android conectado, use `adb devices -l`. O código da versão web anterior foi preservado para quem já tem registros salvos no navegador.
