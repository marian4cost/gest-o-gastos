# Mapa de uso — reservas, investimentos, categorias e cartão

Todos os registros ficam no aparelho. As imagens passam por reconhecimento de texto local, com uma prévia antes de qualquer gravação.

```mermaid
flowchart TD
  Home[Início] --> Pizza[Gastos por categoria: tocar na pizza]
  Pizza --> Cat[Ver gastos e organizar Sem categoria]
  Cat --> Escolher[Selecionar itens → Atribuir categoria]
  Escolher --> Nova[Escolher existente ou criar nova]
  Gastos[Gastos → Investimentos] --> Carteira[Carteira: posições dos ativos]
  Gastos --> Reservas[Reservas: aportes, resgates e rendimentos]
  Gastos --> Notas[Notas: resumos de corretagem]
  Carteira --> Prints[Importar prints → Revisar → Salvar posições]
  Carteira --> Barra[Tocar na barra → Histórico e notas relacionadas]
  Notas --> Revisar[Importar notas em prints → Revisar → Salvar notas]
  Perfil[Perfil → Extratos → Importar extrato] --> Fonte[Conta bancária ou fatura detalhada]
  Fonte --> Previa[Escolher período e conferir prévia]
  Fonte --> Cartao[Fatura: cadastrar/selecionar cartão na própria tela]
  Cartao --> Previa
```

## 1. Reservas e porquinhos

Abra **Gastos → Investimentos → Reservas**. O app identifica descrições de reservas, caixinhas, porquinhos, aplicações, resgates e rendimentos. Esses movimentos ficam fora dos totais de renda e de consumo da Home e do gráfico de pizza.

A tela mostra a **variação identificada nos movimentos importados**, não um saldo bancário garantido: um extrato de um período pode não trazer o valor que já estava guardado antes dele. Para corrigir um item, toque no movimento e ajuste **Área**, **Grupo de investimento** e **Tipo do movimento**. A classificação manual tem prioridade.

## 2. Atualizar a carteira por prints

1. Em **Gastos → Investimentos → Carteira**, toque em **Importar prints**.
2. Selecione uma ou várias imagens da posição dos investimentos.
3. Confira instituição, código do ativo, data da posição, quantidade, preço médio, custo, cotação e valor atual. Campos não reconhecidos ficam sem informação e podem ser preenchidos.
4. Corrija ou confira as inconsistências indicadas. O app não divide o total geral da carteira pelos ativos de um print parcial.
5. Toque em **Salvar posições revisadas**. Importar a mesma posição novamente não duplica o histórico; uma nova data/posição acrescenta uma observação.
6. Toque na **barra do ativo** para abrir quantidades, valores, datas registradas e notas relacionadas.

O histórico começa na primeira evidência cadastrada. Para acompanhar desde o começo, importe registros antigos ou cadastre posições com suas datas reais. Um print atual sozinho não revela compras, vendas ou rentabilidades passadas. **Adicionar posição** permite preencher os dados sem imagem.

## 3. Notas de corretagem

Abra **Gastos → Investimentos → Notas → Importar notas (prints)**. Revise instituição, operação, liquidação, valor líquido com sinal e códigos completos dos papéis; depois use **Salvar notas revisadas**.

As imagens de lista de notas são **resumos**, que podem reunir vários ativos e ter nomes cortados. Elas são guardadas separadamente: o app não transforma o valor líquido em uma compra, não distribui esse valor entre os papéis e não inventa quantidades. Um aluguel com valor zero continua sendo uma nota válida.

Para dados detalhados de cada negociação, abra **Detalhes** no Inter e forneça as informações completas ou preencha a posição correspondente. O Inter disponibiliza notas em **Invest → Ações Brasil → Notas de Corretagem**, conforme sua [Central de Ajuda](https://ajuda.inter.co/investimentos/como-consultar-o-codigo-de-investidor-vinculado-a-inter-dtvm). Também é possível consultar extratos de posição na Área do Investidor da B3. Não há conexão automática com o banco.

## 4. Organizar os gastos da pizza

Em **Início**, toque na pizza ou em **Organizar categorias**. Escolha **Sem categoria** para revisar os itens sem classificação e os antigos “Outros”. Selecione um ou vários itens, toque em **Atribuir categoria** e escolha uma categoria existente ou crie uma nova.

Uma alteração em compra parcelada afeta a categoria da compra e suas parcelas. Em lançamento recorrente, a alteração vale para o mês selecionado. Valores, datas e pagamentos são preservados.

## 5. Importar gastos do cartão

1. Exporte a **fatura detalhada do cartão**, em PDF com texto, CSV ou OFX.
2. Abra **Perfil → Extratos → Importar extrato → Escolher extrato**.
3. Selecione **Fatura de cartão**. Se ainda não houver cartão, toque em **Cadastrar cartão e continuar**. Informe um nome; limite, fechamento e vencimento podem ser preenchidos agora. Não são solicitados número, senha nem código de segurança.
4. Confira o cartão, o **mês de vencimento**, o sinal usado para compras e os itens da prévia.
5. Confirme apenas os itens corretos. Pagamentos de fatura, estornos e possíveis duplicatas ficam para revisão.

O extrato da **conta bancária** mostra o pagamento da fatura, mas não necessariamente as compras do crédito. Esse arquivo não pode ser convertido em uma lista de compras que ele não contém. Para a conta, escolha **Conta bancária**; para o cartão, forneça a fatura correspondente. Uma fatura isolada não informa todas as parcelas futuras.

## Cópia local e atualização

Em **Perfil → Exportar cópia local**, guarde uma cópia antes de fazer alterações grandes. As novas cópias incluem categorias, posições, histórico e notas. **Restaurar cópia** pede confirmação antes de substituir os dados. Cópias antigas continuam aceitas. Atualize o APK oficial sobre a instalação existente, sem desinstalar o app.
