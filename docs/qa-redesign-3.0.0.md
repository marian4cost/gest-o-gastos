# QA da refatoração 3.0.0

Data: 06/12/2026. Aplicativo Flutter/Dart; dados financeiros e preferências no dispositivo.

## Leitura dos extratos

Os modelos de conta Nubank, Inter e Mercado Pago fornecidos foram conferidos localmente, tanto na extração de referência quanto no texto produzido pelo PDFBox Android com a configuração do aplicativo. A comparação independente de data e valor assinado não encontrou movimentos ausentes ou extras. Saldos, subtotais e totais foram reconciliados sem incorporá-los aos lançamentos.

Os arquivos reais, textos extraídos, identificadores, descrições e quantias pessoais não fazem parte do repositório. Os testes usam apenas exemplos fictícios. Foram corrigidos o agrupamento por data/direção, descrições quebradas, cabeçalhos repetidos, coluna de saldo, identificadores de operação e um sufixo descritivo que podia ser confundido com débito.

## Testes automatizados

Cobertura de regressão:

- Importação de PDF, OFX, CSV e XLSX; filtros de período, parcelas e pagamentos de fatura fora das despesas diretas.
- Reimportação sem duplicar registros e manutenção dos movimentos repetidos legítimos do arquivo.
- Preferências locais independentes do livro-caixa, gravações em sequência, temas, avatar e privacidade.
- Gráficos com apenas movimentos liquidados/pagamentos efetivos; centavos preservados e estados vazios.
- Exclusão individual e por seleção, cancelamento, falha de gravação e proteção de cartões vinculados.
- Dados locais inválidos continuam oferecendo restauração pela interface.
- Navegação nova e atualizador, incluindo os erros de rede já tratados anteriormente.

Comandos finais: `flutter analyze --no-pub` sem problemas e `flutter test --no-pub` com **112 testes aprovados**.

## Verificações no Android

A cópia de QA usa um identificador separado da instalação oficial e um livro-caixa fictício.

| Cenário | Resultado |
| --- | --- |
| Home, navegação animada, fluxo de caixa, faturas e gráficos | Aprovado em inspeção visual no POCO X5 Pro 5G |
| Modo claro/escuro, nome e escolha de avatar pela interface | Aprovado |
| Foto fictícia escolhida no seletor Android e reabertura do app | Aprovado; imagem copiada para o armazenamento privado |
| Ocultar valores no histórico e persistência após reiniciar | Aprovado |
| Busca nas atividades, troca do mês e filtros de investimentos/cartão | Aprovado |
| Criar entrada física, abrir novamente e excluir | Aprovado |
| Livro-caixa depois dos testes de perfil e entrada física | Cópia exportada idêntica ao livro-caixa fictício inicial |
| Prévia dos três PDFs bancários no seletor e na interface Android | Aprovado; nenhuma importação dos dados reais foi confirmada |
| Importar PDF fictício com entrada, saída e pagamento de fatura | Apenas entrada e saída selecionadas foram salvas |
| Reimportar esse PDF após reiniciar | Nenhum novo lançamento oferecido; duplicatas e pagamento de fatura ficaram fora |

## Atualização oficial

O APK 3.0.0, código 7, foi verificado com `apksigner` e `aapt`: identificador `com.marianacosta.gastos.app` e mesma assinatura da versão oficial anterior. A instalação por USB foi feita sobre a versão existente.

Foram exportadas cópias locais antes e depois da atualização, pela interface do aplicativo. A comparação do documento completo foi idêntica byte a byte, preservando todos os lançamentos, cartões, compras, parcelas e pagamentos. Nenhum dado fictício foi inserido na instalação oficial. O APK e o manifesto do atualizador usam o mesmo SHA-256 conferido durante a publicação.

## Uso e limites do importador

Sempre confira a prévia e escolha se o arquivo é de conta ou fatura. O período pode ser ajustado antes de confirmar. Pagamentos de fatura identificados no extrato da conta exigem registro na fatura correspondente, evitando contar a mesma despesa duas vezes.

PDFs precisam conter texto selecionável. Arquivos digitalizados como imagem, protegidos por senha ou com estruturas ambíguas são rejeitados com orientação para outra exportação. Uma fatura isolada não fornece o cronograma completo de parcelas futuras; elas continuam disponíveis no cadastro manual e na prévia de XLSX.
