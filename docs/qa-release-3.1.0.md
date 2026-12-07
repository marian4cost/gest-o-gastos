# QA da versão 3.1.0+8

Validação da versão oficial e dos fluxos de importação, organização e armazenamento local em 07/12/2026.

## Verificações automatizadas e pacote

- 178 testes Flutter passaram.
- Análise estática concluída sem problemas.
- APK assinado da versão 3.1.0+8 gerado.

## Android: ambiente isolado

Os testes de gravação utilizaram uma cópia isolada do aplicativo com registros fictícios. As imagens reais foram usadas somente para conferir a prévia de reconhecimento; seus conteúdos não foram salvos nem reproduzidos neste documento.

| Fluxo | Evidência observada | Resultado |
| --- | --- | --- |
| Home e reservas | Movimentos de reserva ficaram fora dos totais da Home; a massa fictícia apresentou variação de R$ 80,00 | Validado na cópia isolada |
| Reconhecimento de carteira | Modelo de imagem de posição reconhecido pelo OCR Android | Prévia conferida; sem gravação |
| Reconhecimento de notas | Modelos de resumo de notas reconhecidos pelo OCR Android | Prévias conferidas; sem gravação |
| Gravação de posições | Duas posições fictícias reconhecidas por OCR foram salvas; tocar na barra abriu o histórico | Validado na cópia isolada |
| Gravação de nota | Uma nota fictícia reconhecida por OCR foi salva após confirmação, sem criar lançamentos financeiros | Validado na cópia isolada |
| Categorias | A pizza abriu a tela de categorias; dois itens foram atribuídos a uma nova categoria | Validado na cópia isolada |

## Cartão e reimportação

- Cartão fictício cadastrado dentro da prévia da fatura.
- Duas compras fictícias salvas; pagamento de fatura ficou fora das compras e dos lançamentos.
- Após reiniciar e atualizar a cópia de QA, a reimportação apresentou zero compras novas e a confirmação permaneceu desabilitada.
- Categoria existente atribuída individualmente, além da criação de categoria com seleção múltipla.

## Recorrências no último APK

No Android, a lista respeitou o mês selecionado e os overrides. A variação acumulada e anterior conferiram; lançamentos pendentes e overrides futuros não integraram a variação efetiva. Os testes automatizados também validam a edição do registro de origem sem gerar uma duplicata mensal.

## Atualização oficial e limpeza

APK 3.1.0+8 instalado por USB sobre a versão oficial, com o mesmo identificador e assinatura. As cópias locais anteriores e posteriores foram comparadas: IDs, valores, datas, categorias, cartões, compras, parcelas, pagamentos e demais campos financeiros anteriores foram preservados. As diferenças admitidas foram apenas os metadados da nova classificação e as coleções novas vazias. Nenhum dado fictício foi inserido no app oficial.

A cópia isolada de QA e sua pasta externa de imagens, PDFs e registros fictícios foram removidas. Foi mantida uma cópia local com informações do usuário. O aplicativo oficial foi deixado na Home.

## Limites do produto

- Notas importadas são resumos de liquidação. Não identificam quantidades nem negociações individuais e não criam compras, vendas ou receitas por ativo.
- O histórico de uma posição começa na primeira evidência cadastrada; uma imagem atual não reconstrói negociações anteriores.
- Um extrato de conta não revela compras do cartão de crédito que não estejam discriminadas no próprio documento. A importação dessas compras requer a fatura detalhada correspondente.
- A leitura de PDF requer texto selecionável; documentos compostos somente por imagens não têm essa leitura garantida.
- Os dados ficam armazenados localmente no aparelho; o reconhecimento das imagens é local. Não há conexão automática com bancos.

## Privacidade das evidências

Este registro contém somente resultados agregados e dados fictícios. Não inclui conteúdo financeiro real, identificadores pessoais, nomes de arquivos pessoais, logs ou credenciais.
