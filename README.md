# Gestão de gastos

App Flutter para Android que reúne receitas, despesas diretas, cartões e faturas. Os dados ficam no próprio aparelho.

## Instalar e atualizar

Baixe o APK da [release mais recente](https://github.com/marian4cost/gest-o-gastos/releases/latest) e confirme a instalação no Android. Dentro do app, a opção **Verificar atualização** consulta o GitHub. Quando houver uma versão mais recente, toque em **Atualizar** e confirme no instalador do Android. A opção **Ativar avisos de atualização** permite receber notificações quando o Android executar a consulta periódica e as notificações do app estiverem autorizadas.

Uma atualização oficial instala a nova versão sobre a anterior com o mesmo identificador e a mesma assinatura. Ela mantém o armazenamento privado do app. O GitHub fornece as informações da versão e o APK. Receitas, gastos, cartão e faturas não são enviados ao GitHub ou a um servidor de dados.

Use **Exportar cópia local** e **Restaurar cópia local** nas configurações se precisar levar os registros da prévia para a instalação oficial ou guardar uma cópia fora do app. O arquivo JSON deve ficar no armazenamento do aparelho e contém os seus dados financeiros. A restauração pede confirmação antes de substituir os registros atuais.

A instalação oficial usa o identificador `com.marianacosta.gastos.app` e pode ser instalada ao lado da prévia de desenvolvimento. Se a sua prévia ainda não tiver a opção de cópia, atualize a prévia com uma compilação de migração usando o identificador antigo e a mesma chave de depuração original.

## Importar planilha

1. No Google Planilhas, baixe uma cópia pelo menu **Arquivo → Fazer download → Microsoft Excel (.xlsx)**.
2. No app, toque no ícone **Importar planilha** e escolha o XLSX.
3. Na prévia, confira o valor total da compra, o cronograma das parcelas e o destino dos pagamentos. Desmarque os itens que deseja deixar de fora.
4. Os registros são salvos quando você toca em **Confirmar importação**. Configure o fechamento e vencimento dos cartões importados em **Cartões** quando os dias não estiverem na planilha.

A importação lê as abas de meses e a área de cartões. Abas de modelo, investimentos e proventos ficam fora. O importador trata as linhas 1/N como partes de uma única compra quando o valor, a numeração e o mês são compatíveis. Compras em parcelas entram no orçamento pelo vencimento. Pagamentos identificados com fatura compatível entram apenas no caixa, na data informada. Linhas sem evidência suficiente aparecem na prévia com o motivo pelo qual ficaram de fora.

## Importar extrato

1. Exporte o período desejado pelo app ou site do banco em **OFX**, **CSV** ou **PDF com texto selecionável**. Para CSV, inclua data, descrição e valor, com valores assinados ou uma indicação de débito e crédito.
2. Em **Extratos → Escolher extrato**, abra o arquivo. Ajuste as datas se quiser importar só uma parte. Para CSV e PDF, informe se o arquivo é de conta bancária ou fatura de cartão.
3. Para faturas, escolha o cartão que você já cadastrou, o mês de vencimento e o sinal usado para compras. Cada compra é registrada pelo valor que apareceu nessa fatura. O app não cria parcelas futuras com base apenas no extrato.
4. Confira a prévia e confirme só os lançamentos que deseja guardar. Duplicatas reconhecidas, pagamentos de fatura identificados no extrato da conta e linhas que exigem revisão ficam fora. Registre a baixa de um pagamento pelo cartão correspondente.

O app lê o arquivo e grava os lançamentos no aparelho. Para PDF, o extrato precisa mostrar data completa, descrição e valor de cada movimentação na mesma linha. PDFs digitalizados, protegidos por senha ou com colunas ambíguas exigem uma exportação em OFX ou CSV. No caso de CSV sem identificação de origem, o app compara data, descrição e valor para evitar duplicatas. Importar o mesmo arquivo novamente não gera novos lançamentos.

## Acompanhar gastos

- **Resumo** apresenta orçamento, caixa, participação das categorias nos gastos e um gráfico de receitas e despesas dos últimos seis meses. Toque em um mês no gráfico para consultar o detalhe.
- **Lançamentos** reúne receitas e despesas diretas, inclusive recorrências com baixa por ocorrência.
- **Cartões** reúne compras parceladas, próxima fatura, saldo em aberto e pagamentos parciais.
- **Análise** mostra maiores categorias, variações mensais quando há base para comparar, cobranças repetidas e compromissos futuros. A classificação local usa regras para descrições reconhecidas.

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
python3 tool/generate_update_manifest.py v2.2.3 build/app/outputs/flutter-apk/app-release.apk --output /tmp/gestao-gastos-update.json
```

O atualizador lê `gestao-gastos-update.json` do download direto da release mais recente. Esse arquivo contém somente a tag, as notas, o nome, o tamanho e o SHA-256 do APK. Se o arquivo estiver ausente, o app consulta a API REST para manter a compatibilidade com releases anteriores.
