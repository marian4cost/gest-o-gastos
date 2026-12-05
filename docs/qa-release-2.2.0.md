# Pilha de QA — Android 2.2.0

Esta pilha cobre cadastro financeiro manual, parcelas, importação local de extratos e faturas, armazenamento, gráficos e atualização. Use somente dados fictícios nos cenários que gravam no aparelho. Registre cada execução como **Aprovado**, **Parcial**, **Falhou** ou **Pendente**, com versão, aparelho e observação curta.

## Execução automatizada

Na raiz do repositório, execute os comandos abaixo.

```sh
flutter analyze
flutter test --reporter expanded
node --test finance.test.mjs
```

Os arquivos de teste existentes cobrem leitura XLSX, CSV, OFX e PDF, períodos e duplicatas, vínculo de pagamentos de fatura e compras parceladas, persistência local e dados legados, cópia local, gráficos e contrato do atualizador. Os testes de widget cobrem a prévia e a confirmação da importação.

## Roteiro no Android

### Preparação e instalação

1. Anote o modelo do aparelho, Android, versão e identificador instalados. Verifique as permissões de armazenamento seletivo e notificações quando aplicáveis.
2. Use uma instalação de teste separada ou exporte antes uma cópia local dos dados existentes. Não remova a instalação com dados pessoais.
3. Gere ou instale fixtures criadas só para QA. Não use extratos bancários reais. A pasta temporária do dispositivo não deve ser copiada ao Git.

### Fluxos funcionais

| ID | Cenário e passos | Resultado esperado |
| --- | --- | --- |
| QA-01 | Registre uma receita fictícia de R$ 3.500,00 e uma despesa manual de R$ 45,99. Encerre e reabra o app. | Valores, datas, categorias e descrições persistem e aparecem nos totais corretos. |
| QA-02 | Cadastre manualmente um cartão de teste. Registre uma compra de R$ 100,01 em três parcelas nos meses consecutivos. | A compra fica vinculada ao cartão. As parcelas somam R$ 100,01, distribuídas como R$ 33,34, R$ 33,34 e R$ 33,33. |
| QA-03 | Na área de cartões, registre pagamento parcial de R$ 30,00 para a primeira fatura. Feche e reabra o app. | A primeira fatura exibe R$ 3,34 em aberto. O pagamento aparece no caixa e não cria uma segunda despesa de compra no orçamento. |
| QA-04 | Importe uma planilha sintética com uma compra parcelada, o pagamento de fatura correspondente e uma linha ambígua. Confira a prévia, saia sem salvar e abra novamente. | A prévia explica parcelas, pagamento e motivo da revisão. Cancelar não altera o ledger. O pagamento entra no caixa somente após confirmação. |
| QA-05 | Reimporte a mesma planilha depois de confirmá-la. | As compras já registradas são identificadas. Não há nova parcela ou despesa duplicada. |
| QA-06 | Em **Extratos**, importe um CSV fictício delimitado por ponto e vírgula com salário `3500,00`, compra `-45,99`, uma linha de saldo e outra data fora do intervalo. Selecione somente o período da movimentação. | A prévia inclui receita e compra dentro do período, converte os valores corretamente e ignora saldo e data fora do período. |
| QA-07 | Importe um OFX sintético de conta com crédito, débito e transferência própria. Confirme apenas os dois primeiros após conferir a revisão. | Créditos e débitos ficam com tipo e sinal corretos. A transferência própria fica em revisão e não altera os totais. |
| QA-08 | Reimporte o mesmo CSV e OFX. Em um CSV sem identificador, repita também data, descrição e valor de uma despesa manual. | Lançamentos repetidos são apontados como possíveis duplicatas. Nenhuma reimportação automática cria outro lançamento. |
| QA-09 | Importe uma fatura fictícia em CSV ou PDF de texto. Selecione cartão manual, vencimento e sinal de compras. Inclua compra de R$ 42,50 e pagamento. | As compras são associadas ao cartão e vencimento escolhidos. O pagamento não vira compra nem cria parcelas futuras. |
| QA-10 | Importe um PDF sintético com uma movimentação por linha e texto selecionável. Confira data, descrição, valor, sinal e totais antes de confirmar. | A prévia corresponde ao texto e aos valores do arquivo. |
| QA-11 | Repita com PDF digitalizado, protegido por senha ou com saldo e valor em colunas ambíguas. | O app explica que não conseguiu ler o extrato com segurança e preserva os dados salvos. |
| QA-12 | Exporte cópia local JSON dos dados fictícios. Abra a restauração, cancele e confira. Abra de novo e confirme a restauração. | Cancelar não altera dados. Confirmar restaura cartão, receitas, despesas, faturas e pagamentos. |
| QA-13 | Confira o gráfico de receitas e despesas dos últimos seis meses. Toque em um mês que recebeu os dados de QA. | Séries e totais correspondem aos lançamentos; selecionar o mês abre o respectivo detalhe. |
| QA-14 | Instale um APK futuro com versão maior, mesmo identificador e assinatura. Compare os registros antes e depois. | A instalação por cima mantém a área de dados privada e os mesmos cartões e lançamentos. |
| QA-15 | Na versão oficial, use **Verificar atualização** com uma release estável mais nova disponível. Confira release, APK e confirmação do instalador Android. | O app valida a versão publicada, abre o instalador do sistema e mantém os dados após a atualização confirmada. |
| QA-16 | Acione atualização sem internet ou com release sem asset válido. | O app informa a falha, sem abrir um APK inválido ou alterar os registros. |

### APK e regressão

1. Confirme que o APK esperado instala e inicia no aparelho. Registre versão, identificador e arquitetura.
2. Valide a assinatura com `apksigner verify --verbose --print-certs <apk>` e o SHA-256 com `sha256sum <apk>`. O pacote deve coincidir com o usado pela instalação de destino.
3. Repita os cenários QA-01, QA-03, QA-05 e QA-12 após atualizar. Confirme que importação de extrato não transforma pagamento de fatura em despesa duplicada.
4. Consulte o logcat se ocorrer falha de leitura ou fechamento. Omitir dados financeiros reais ao compartilhar logs.

## Falhas identificadas e correções

Um PDF com a linha `10/11/2026 Notebook parcela 03/10 150,00` fazia o leitor cortar o `10` da descrição. O parser agora preserva `Notebook parcela 03/10` e lê R$ 150,00, inclusive quando a linha termina com uma coluna de saldo. Na prévia Android, um PDF textual também recebia o rótulo “CSV sem conta identificada”. A prévia passou a nomear o formato do arquivo e a manter o aviso de possíveis duplicatas. No Xiaomi, conceder a permissão depois de baixar a atualização reiniciou a tela do app. O atualizador passou a pedir a autorização antes de baixar e a instruir a tocar em **Atualizar** novamente. A consulta também passou a mostrar o motivo da falha recebido do Android, incluindo falhas de rede e limite do GitHub. As correções estão no código testado nesta rodada. O APK público 2.2.0 continua vinculado ao commit original da tag.

## Registro de resultados

Execução de 5 de dezembro de 2026. O APK público verificado é o da tag `v2.2.0`, commit `d565637`. Os testes de regressão também abrangem a correção local identificada nesta rodada.

| Camada | Resultado | Evidência |
| --- | --- | --- |
| Análise Flutter | Aprovado | `flutter analyze --no-pub` sem problemas. |
| Testes Flutter | Aprovado | 65 testes passaram. Incluem as mensagens de falha de rede e limite do GitHub e regressões para duas compras idênticas no mesmo dia, reimportação de PDF, pagamento de fatura e descrição com `03/10`. |
| Testes JavaScript | Aprovado | `node --test finance.test.mjs` passou. |
| APK público | Aprovado | Certificado verificado, pacote `com.marianacosta.gastos.app`, versão `2.2.0+3` e três arquiteturas. O download público respondeu HTTP 200 com 62.364.145 bytes. |
| Instalação isolada por USB | Aprovado | POCO X5 Pro 5G (`22101320I`), pacote `com.marianacosta.gastos.qa`, versão 2.2.0. Instalação confirmada no aviso padrão do Xiaomi. |


### Resultados no aparelho

| ID | Resultado | Evidência |
| --- | --- | --- |
| QA-01 | Aprovado | Receita manual de R$ 3.500,00 e despesa de R$ 45,99 foram salvas e entraram nos totais após fechar e reabrir o app. |
| QA-02 | Aprovado | Cartão e compra de R$ 100,01 em três parcelas cadastrados manualmente. A divisão exata também foi conferida na prévia XLSX. |
| QA-03 | Aprovado | Pagamento de R$ 30,00 vinculado via XLSX e mais R$ 5,00 registrados manualmente. A fatura de R$ 75,84 manteve o total e passou a mostrar R$ 40,84 em aberto. |
| QA-04 e QA-05 | Aprovado | Prévia XLSX revisada e cancelada. Após a importação, a reabertura marcou compras e pagamentos existentes e desativou a confirmação. |
| QA-06 e QA-07 | Aprovado | CSV mostrou R$ 100,00 de entrada, R$ 20,00 de saída e deixou o pagamento em revisão. OFX mostrou crédito e débito, sinalizou transferência e excluiu uma linha no recorte por período. |
| QA-08 | Aprovado | Reimportações CSV e OFX mostraram duplicatas e desativaram a confirmação. Colisão com lançamento manual coberta na suíte automatizada. |
| QA-09 | Aprovado | Uma compra de R$ 42,50 entrou na fatura de dezembro; o pagamento do CSV ficou fora da importação de compras. |
| QA-10 | Aprovado | PDF real aberto pelo seletor nativo, com crédito de R$ 150,00 e débito de R$ 25,50. A prévia originalmente chamava o PDF de CSV. A legenda “PDF sem conta identificada” foi confirmada no build 4 e coberta em teste. |
| QA-11 | Aprovado | PDFs reais compostos por imagem e protegidos por senha foram recusados com mensagens específicas. Colunas ambíguas são cobertas nos testes de parser. |
| QA-12 | Aprovado | Exportação JSON, cancelamento da restauração e restauração confirmada com oito lançamentos, um cartão e os pagamentos da fatura. |
| QA-13 | Aprovado | O gráfico refletiu os totais e o toque no mês mudou o orçamento exibido. |
| QA-14 | Aprovado | Atualização USB do código 3 para 4 no pacote isolado. O SHA-256 do armazenamento privado permaneceu idêntico e os totais reapareceram após reabrir. |
| QA-15 | Aprovado | A base assinada 2.1.0 encontrou a release pública e baixou o APK. Após o limite do GitHub, uma base temporária com metadados públicos verificados reaproveitou o APK do primeiro download, validou hash e assinatura e abriu o instalador pelo botão **Atualizar**. O Android instalou a versão 2.2.0 e os totais, o cartão e a fatura foram preservados. |
| QA-16 | Aprovado | Wi-Fi e dados móveis desativados só para a cópia temporária. A consulta exibiu a falha, os registros fictícios continuaram visíveis e o Android não abriu o instalador. Também foi observado HTTP 403 por limite do GitHub e validada sua mensagem nos testes Flutter. |


O SHA-256 do APK público é `0c484f14e81fca0fae9c745fa6575039e81864932777fca2e780710e5dfcc4e3`.

As duas instalações temporárias foram removidas do aparelho. O pacote pessoal `com.marianacosta.gastos` permaneceu instalado. Os metadados usados para contornar a indisponibilidade durante o teste não fazem parte do código publicado.
