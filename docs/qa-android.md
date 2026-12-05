# QA do Gestão de gastos para Android

## Verificações automatizadas

Execute `flutter analyze` e `flutter test`. A suíte cobre leitura de XLSX, linhas sem data, prévia e cancelamento pela interface, consistência das parcelas, recusa de compras sem cartão vinculado, pagamentos de fatura sem duplicar despesas, idempotência, gráficos, armazenamento legado, cópia local e contrato Flutter do atualizador.

## Roteiro no Android

| Caso | Ação e resultado esperado |
| --- | --- |
| Importação e prévia | Abra um XLSX sintético com uma compra de R$ 100,01 em três parcelas. A prévia mostra R$ 33,34, R$ 33,34 e R$ 33,33 nos três meses. Voltar antes de confirmar preserva os registros anteriores. |
| Pagamento de fatura | Inclua um pagamento de R$ 30,00 identificado pelo cartão e pelo mês. A fatura de R$ 33,34 fica com saldo de R$ 3,34. O caixa registra os R$ 30,00 e o orçamento registra a parcela uma única vez. |
| Linha ambígua ou incompleta | Um pagamento sem cartão e uma compra com meses conflitantes aparecem em revisão. Nenhum deles entra nos totais. |
| Reimportação | Reabra o XLSX que acabou de ser importado. A confirmação deve ficar desativada quando todos os itens já existem ou estão em revisão. |
| Extrato de conta | Em **Extratos**, abra um OFX ou CSV fictício com uma entrada, uma saída e um pagamento de fatura. Escolha um intervalo dentro das datas do arquivo. Confira os valores e confirme. Datas fora do intervalo e o pagamento de fatura identificado não entram no orçamento. |
| Extrato em PDF | Abra um PDF fictício com texto selecionável e uma movimentação por linha. Compare data, descrição, sinal e valor com o documento antes de confirmar. Em um PDF digitalizado ou com colunas ambíguas, o app deve explicar a falha e preservar os lançamentos existentes. |
| Extrato de fatura | Cadastre um cartão manualmente, abra o arquivo da fatura e selecione o cartão, o vencimento e o sinal usado para compras. Confira a prévia e confirme uma compra. Ela deve aparecer somente na fatura escolhida, sem gerar parcelas futuras por conta própria. |
| Reimportação do extrato | Abra novamente o mesmo extrato. As movimentações já salvas devem aparecer como possíveis duplicatas, com a confirmação desativada se nada novo estiver selecionado. |
| Persistência | Feche e reabra o app. Confira lançamentos, cartão, faturas e baixa. Depois repita após instalar um APK com código de versão maior, mesmo identificador e mesma assinatura. |
| Cópia local | Exporte os registros da instalação de teste para arquivo JSON local. Abra a cópia na instalação oficial. Cancele a primeira prévia de restauração e confira que nada mudou. Depois confirme e compare os registros. |
| Gráficos | Confira receitas e despesas dos últimos seis meses e toque em um mês. O orçamento muda para o mês escolhido. Com o app vazio, o gráfico apresenta o estado sem lançamentos. |
| Atualização | Em uma instalação oficial anterior, abra **Verificar atualização** após publicar um APK assinado de uma versão superior. Baixe dentro do app, confira a tela do instalador Android e confirme. A ideia é preservar os mesmos registros após a atualização. |
| Avisos | Ative avisos, autorize notificações no Android e publique uma versão superior. Após a consulta periódica do sistema, deve haver um aviso por versão. Toque nele para voltar ao app. |
| APK | Confira identificador, versão, arquiteturas, assinatura do APK com `apksigner verify` e SHA-256 antes de postar. Compare a soma SHA-256 com o asset do GitHub depois da publicação. |

Use registros fictícios nos testes que gravam dados no aparelho. A exportação real do Google Planilhas pode ser validada localmente sem gravar registros nem incluir seus dados nas fixtures do Git.
