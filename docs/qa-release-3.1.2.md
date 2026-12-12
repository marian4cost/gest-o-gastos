# QA da versão 3.1.2+10

Pilha de validação de 12/12/2026 para fatura Nubank e transferências próprias. Documentos pessoais servem apenas como referência privada de layout; fixtures e dados gravados no QA são fictícios.

## Pilha automatizada

- [x] Ler somente transações da fatura Nubank, sem duplicar explicações de financiamento ou simulações futuras.
- [x] Usar vencimento para mês/ano, inclusive dezembro/janeiro, e preservar sinais de pagamentos/créditos.
- [x] Preservar numeração impressa sem inventar parcelas futuras.
- [x] Separar principal de conversões de limite e conservar encargos e dívida do cartão.
- [x] Recusar movimentos sem valor, datas inválidas, principal sem detalhamento, resumo incompleto ou divergência superior a dois centavos.
- [x] Manter valores de cada linha quando o próprio PDF tem diferença de arredondamento de até dois centavos; avisar na prévia.
- [x] Comparar destinatário exato com o nome completo atual do perfil; não classificar por primeiro nome, nome parcial, nome de loja ou titular de documento de terceiro.
- [x] Aplicar alteração do nome do perfil aos registros antigos sem reescrever o ledger.
- [x] Excluir transferências de conta próprias de receitas, despesas, pizza e evolução; manter registros no histórico.
- [x] Excluir apenas principal do gasto financiado, mantendo encargos como despesa e valor integral na fatura.
- [x] Distribuir centavos de principal em compras parceladas sem alterar o total da dívida.
- [x] Não gravar a identidade transitória de análise no ledger nem na cópia local.
- [x] Reimportar sem novas compras nem pagamento duplicado.
- [x] Suíte completa: 208 testes passaram; análise estática sem problemas.

## Pilha no celular (instalação isolada)

- [x] Prévia de PDF fictício com layout Nubank: compras, pagamento, transferência própria e financiamento de terceiro.
- [x] Conferir aviso de arredondamento sem reescrever valores.
- [x] Confirmar importação fictícia; conferir dívida integral e gastos líquidos de principal.
- [x] Reiniciar e reimportar o mesmo arquivo; confirmação bloqueada para duplicatas.
- [x] Nome completo do perfil identifica contraparte própria; editar nome recalcula a classificação sem apagar registros.
- [x] Nome parcial e destinatário diferente permanecem como gastos normais.
- [x] Controle manual de transferência própria em um registro fictício.
- [x] Cancelar configuração de nomes adicionais sem gravar dados.
- [x] Inspecionar as telas no aparelho, incluindo rolagem e confirmação.

## Pacote, publicação e preservação

- [x] APK 3.1.2+10 assinado com o mesmo pacote/chave e versão superior; arquiteturas arm64-v8a, armeabi-v7a e x86_64 conferidas.
- [x] Oficial 3.1.2+10 instalado por USB sobre a versão anterior, sem desinstalar. Cópias locais antes/depois integralmente iguais, preservando lançamentos, cartão, compras e categorias existentes.
- [x] Nome completo confirmado no Perfil; os totais reais de novembro conferiram com a exclusão de quatro transferências próprias. Nenhum dado da fatura de terceiro foi importado no oficial.
- [x] Cópia isolada e pasta de PDFs/CSV/JSON fictícios removidas; somente o oficial permanece instalado, com uma cópia local real mantida.
- [x] Commits com marian4cost enviados à main e tag v3.1.2 publicada; release estável com APK e manifesto de integridade.
- [x] Uploads com SHA-256 remoto conferido, manifesto público latest idêntico ao gerado e APK público HTTP 200 com tamanho correto. O atualizador oficial confirmou “Você já está na versão mais recente.”, sem erro de limite do GitHub.

## Roteiro de uso

O app usa **Perfil → Editar perfil → Nome** como identidade principal. Ao analisar arquivos ou lançamentos existentes, transferências com destinatário exatamente igual ao nome completo ficam fora de ganhos/gastos. Em **Perfil → Extratos → Importar extrato → Transferências próprias**, é possível conferir essa identidade e cadastrar grafias adicionais usadas pelo banco. Só inclua nomes seus.

Para casos sem identificação suficiente, edite o lançamento e use **Transferência entre minhas contas**. Esse controle preserva o registro. No cartão, a fatura continua incluindo a dívida e os encargos; somente o principal identificado deixa de ser consumo. Juros/IOF discriminados continuam como despesa.

Importe a fatura PDF completa em **Perfil → Extratos → Importar extrato**. Selecione/cadastre o cartão e confira a prévia. Saldo anterior, pagamentos e explicações de financiamento não são novas compras; a baixa deve ser conferida em **Gastos → Cartão**. A indicação de parcela não reconstrói o cronograma futuro. Faturas pertencentes a outras pessoas não definem sua identidade de transferência.

## Correção encontrada no QA do aparelho

O corretor do teclado alterava partes de nomes próprios. A autocorreção e as sugestões foram desativadas nos campos de identidade do Perfil e nas grafias adicionais de transferências. No Android, o nome digitado foi conferido antes de salvar e ao reabrir o editor; passou a permanecer exatamente como informado, sem alterar o ledger.

## Publicação conferida

Release v3.1.2 estável publicada com APK assinado (96.352.224 bytes), SHA-256 `39bf56295e9d23567e513f4a851fcce185228edc873a7345d40118505b713031`. A tag referencia o código testado; este registro final de validação não altera o aplicativo. O reenvio do APK por HTTP/2 concluiu após uma interrupção da conexão inicial; ambos os assets foram verificados antes de publicar.
