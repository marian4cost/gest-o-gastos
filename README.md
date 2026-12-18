# Gestão de gastos

App Flutter para Android que reúne receitas, despesas diretas, cartões e faturas. Os dados ficam no próprio aparelho.

Na versão 3.2, o foco é monitorar ganhos e gastos de cada mês. A área de investimentos foi substituída por **Gastos → Reserva**, com aportes, resgates e rendimentos da reserva de emergência. Carteira por ativo, notas de corretagem e leitura de prints foram removidas. As importações de extratos e faturas, os gráficos e a organização de categorias continuam disponíveis.

A reserva mostra a variação dos movimentos liquidados até o mês escolhido, incluindo o histórico anterior. Não consulta saldo bancário nem inventa valores ausentes. Aplicações, resgates e transferências próprias identificadas ficam fora do consumo mensal. Registros antigos permanecem compatíveis com cópias locais; a atualização não apaga dados automaticamente.

Veja o [mapa de uso da versão 3.2](docs/mapa-de-uso-3.2.0.md), com o passo a passo para importar extratos e faturas sem duplicar os gastos e acompanhar a reserva. Os resultados dos testes estão no [registro de QA](docs/qa-release-3.2.0.md).

## Instalar e atualizar

Baixe o APK da [release mais recente](https://github.com/marian4cost/gest-o-gastos/releases/latest) e confirme a instalação no Android. Em **Perfil → Verificar atualizações**, o app consulta o GitHub. Quando houver uma versão mais recente, toque em **Atualizar** e confirme no instalador do Android. A opção **Avisos de atualização** permite receber notificações quando o Android executar a consulta periódica e as notificações do app estiverem autorizadas.

Uma atualização oficial instala a nova versão sobre a anterior com o mesmo identificador e a mesma assinatura. Ela mantém o armazenamento privado do app. O GitHub fornece as informações da versão e o APK. Receitas, gastos, cartão e faturas não são enviados ao GitHub ou a um servidor de dados.

Use **Exportar cópia local** e **Restaurar cópia** no perfil se precisar levar os registros da prévia para a instalação oficial ou guardar uma cópia fora do app. O arquivo JSON deve ficar no armazenamento do aparelho e contém os seus dados financeiros. A restauração pede confirmação antes de substituir os registros atuais.

A instalação oficial usa o identificador `com.marianacosta.gastos.app` e pode ser instalada ao lado da prévia de desenvolvimento. Se a sua prévia ainda não tiver a opção de cópia, atualize a prévia com uma compilação de migração usando o identificador antigo e a mesma chave de depuração original.

## Importar planilha

1. No Google Planilhas, baixe uma cópia pelo menu **Arquivo → Fazer download → Microsoft Excel (.xlsx)**.
2. No app, abra **Perfil → Extratos → Histórico → Importar planilha XLSX**.
3. Na prévia, confira o valor total da compra, o cronograma das parcelas e o destino dos pagamentos. Desmarque os itens que deseja deixar de fora.
4. Os registros são salvos quando você toca em **Confirmar importação**. Configure o fechamento e vencimento dos cartões importados em **Gastos → Cartão** quando os dias não estiverem na planilha.

A importação lê as abas de meses e a área de cartões. Abas de modelo, investimentos e proventos ficam fora. O importador trata as linhas 1/N como partes de uma única compra quando o valor, a numeração e o mês são compatíveis. Compras em parcelas entram no orçamento pelo vencimento. Pagamentos identificados com fatura compatível entram apenas no caixa, na data informada. Linhas sem evidência suficiente aparecem na prévia com o motivo pelo qual ficaram de fora.

## Importar extrato

1. Exporte o período desejado pelo app ou site do banco em **OFX**, **CSV** ou **PDF com texto selecionável**. Para CSV, inclua data, descrição e valor, com valores assinados ou uma indicação de débito e crédito.
2. Em **Perfil → Extratos → Importar extrato → Escolher extrato**, abra o arquivo. Ajuste as datas se quiser importar só uma parte. Para CSV e PDF, informe se o arquivo é de conta bancária ou fatura de cartão.
3. Para faturas, escolha o cartão que você já cadastrou, o mês de vencimento e o sinal usado para compras. Cada compra é registrada pelo valor que apareceu nessa fatura. O app não cria parcelas futuras com base apenas no extrato.
4. Confira a prévia e confirme só os lançamentos que deseja guardar. Duplicatas reconhecidas, pagamentos de fatura identificados no extrato da conta e linhas que exigem revisão ficam fora. Registre a baixa de um pagamento em **Gastos → Cartão**, na fatura correspondente.

O app lê o arquivo e grava os lançamentos no aparelho após sua confirmação. O leitor de PDF reconhece os modelos de extrato de conta do Nubank, Inter e Mercado Pago, incluindo datas agrupadas, descrições em mais de uma linha e colunas de valor e saldo. Saldos, resumos e totais não viram lançamentos. PDFs digitalizados, protegidos por senha ou com um formato ambíguo exigem outra exportação em OFX ou CSV. No caso de arquivos sem identificação de origem, o app compara data, descrição e valor para evitar duplicatas. Importar o mesmo arquivo novamente não gera novos lançamentos.

Para a **fatura PDF do Mercado Pago**, envie o documento completo com a área **Detalhes de consumo**. O app reconhece o mês pelo vencimento e reúne as seções de cartão físico e virtual na mesma fatura. Selecione o cartão cadastrado ou use **Cadastrar cartão e continuar**, confira as compras e toque em **Confirmar importação**. Pagamentos e estornos ficam em revisão; resumos, subtotais e demonstrativos de parcelas futuras não viram compras. Uma fatura quitada ainda pode conter compras para importar. Se o subtotal de uma seção não conferir, o app pede que você confira o PDF antes de salvar.

A **fatura PDF do Nubank** com a área **Transações** também é reconhecida: compras, financiamentos e pagamentos são separados; explicações de juros e simulações futuras não viram compras. O mês vem do vencimento. Se o próprio documento tiver diferença de arredondamento de até dois centavos entre linhas e resumo, a prévia avisa e mantém os valores impressos. Diferenças maiores ou dados incompletos bloqueiam a leitura. Saldo anterior e baixas de fatura exigem conferência em **Gastos → Cartão**.

## Transferências entre suas contas

Use seu **nome completo em Perfil → Editar perfil**. A comparação considera o destinatário exato das transferências, com normalização de maiúsculas e acentos. Apenas o primeiro nome, um nome parcial, nomes de lojas e o titular de um documento de outra pessoa não definem uma transferência própria.

Transferências de conta para você ficam fora de receitas, despesas e gráficos. Os registros anteriores continuam no histórico, e uma mudança no nome do perfil atualiza a análise sem apagar lançamentos. Para uma grafia diferente usada pelo banco, abra **Perfil → Extratos → Importar extrato → Transferências próprias** e informe somente nomes adicionais seus. Para corrigir um caso individual, edite o registro e use **Transferência entre minhas contas**.

No cartão, o principal identificado da transferência deixa de ser consumo; **a dívida integral permanece na fatura**. Juros e IOF discriminados continuam como despesa. A fatura não é conectada ao banco nem paga automaticamente. Cada importação continua dependendo da sua conferência e confirmação.

## Acompanhar gastos

- **Início** reúne faturas, entradas e saídas pagas, movimento líquido, evolução do caixa e distribuição dos gastos por categoria.
- **Atividades** apresenta o histórico por data, com busca e filtros de entradas, saídas, pagamentos e compras de cartão.
- **Gastos** filtra contas gerais, cartões e reserva de emergência. Use o calendário para escolher o mês. Os ícones de lixeira e o botão Selecionar permitem remover registros após confirmação.
- **Perfil** guarda nome, avatar ou foto local, tema, sons e vibração. Também dá acesso aos extratos, cópia local e atualizações.
- O botão de olho oculta os valores e essa preferência é mantida ao reabrir. O gráfico de evolução usa movimentações liquidadas e pagamentos efetivos de fatura.

O app trabalha com lançamentos inseridos ou importados de arquivos. A versão web anterior mantinha seus dados no navegador e o Android usa um armazenamento separado.

## Desenvolvimento Android

```bash
flutter pub get
flutter analyze
flutter test
flutter run -d <dispositivo>
```

Para verificar o Android conectado, use `adb devices -l`. O código da versão web anterior foi preservado para quem já tem registros salvos no navegador.

## Gerar uma release Android

No desenvolvimento local, mantenha `android/key.properties` e o keystore correspondente fora do Git e com acesso restrito. As propriedades esperadas são `storeFile` (caminho relativo à pasta `android`), `storePassword`, `keyAlias` e `keyPassword`. Use a mesma chave de assinatura em cada versão oficial e faça uma cópia de segurança dela em armazenamento local protegido.

Aumente a versão e o número de compilação em `pubspec.yaml`, gere o APK com `flutter build apk --release` e publique o binário como `gestao-gastos-android.apk` em uma release estável do GitHub. A tag deve seguir `vMAIOR.MENOR.CORREÇÃO`. O atualizador valida o SHA-256 publicado para o arquivo e valida o identificador, a assinatura e o código da versão do APK antes de abrir o instalador do Android.

Gere também o manifesto com Python 3.11 ou superior e anexe os dois arquivos ao mesmo rascunho antes de publicar a release estável mais recente.

```sh
python3 tool/generate_update_manifest.py v3.2.0 build/app/outputs/flutter-apk/app-release.apk --output /tmp/gestao-gastos-update.json
```

O atualizador lê `gestao-gastos-update.json` do download direto da release mais recente. Esse arquivo contém somente a tag, as notas, o nome, o tamanho e o SHA-256 do APK. Se o arquivo estiver ausente, o app consulta a API REST para manter a compatibilidade com releases anteriores.
