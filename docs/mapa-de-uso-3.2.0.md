# Mapa de uso — versão 3.2.0

O app acompanha ganhos e gastos de cada mês e mantém um espaço simples para reserva de emergência. Os dados ficam no aparelho. As informações são atualizadas quando você importa arquivos ou cadastra movimentos; não há conexão automática com o banco.

## Onde encontrar cada função

| Quero… | Caminho |
| --- | --- |
| Conferir ganhos, saídas pagas e gráficos | Início → escolher mês |
| Pesquisar ou editar um lançamento | Atividades → tocar no registro |
| Importar conta ou fatura | Perfil → Extratos → Importar extrato |
| Cadastrar cartão ou conferir uma fatura | Gastos → Cartão |
| Registrar aporte, resgate ou rendimento | Gastos → Reserva → Adicionar movimento |
| Organizar os gastos por categoria | Início → pizza de gastos / Organizar categorias |
| Guardar uma cópia no aparelho | Perfil → Exportar cópia local |
| Consultar nova versão | Perfil → Verificar atualizações |

## 1. Preparar o app

Em **Perfil → Editar perfil**, informe seu nome completo como aparece nas transferências do banco. Isso ajuda a identificar transferências entre suas próprias contas. O primeiro nome sozinho não é suficiente. Se houver outras grafias suas nos documentos, cadastre-as em **Perfil → Extratos → Importar extrato → Transferências próprias**.

Cadastre cada cartão uma única vez em **Gastos → Cartão → Cartão**. Informe nome, fechamento e vencimento corretamente. Na importação da fatura também existe **Cadastrar cartão e continuar**. Nas próximas importações, selecione esse mesmo cadastro.

## 2. Importar o extrato da conta

1. Exporte o período no banco em **OFX, CSV ou PDF com texto selecionável**. O leitor de PDF de conta reconhece os modelos implementados de Nubank, Inter e Mercado Pago. Prints, PDFs digitalizados e documentos protegidos por senha não são lidos por esse fluxo.
2. Abra **Perfil → Extratos → Importar extrato → Escolher extrato**.
3. Selecione o arquivo e confira o período. Quando solicitado, escolha **Conta bancária**.
4. Confira cada linha da prévia: valor, sinal, data e descrição. Salário/Pix recebido legítimo deve ser entrada; compras no débito e contas pagas devem ser saída.
5. Deixe fora pagamentos de fatura e transferências próprias que não sejam novos ganhos ou consumo. Quando reconhecidos, o app já os coloca em revisão, fora da importação normal. Se uma descrição diferente passar como saída comum, desmarque-a antes de confirmar.
6. Confira os movimentos de reserva e confirme somente os registros que quer guardar em **Confirmar importação**.

O saldo inicial/final impresso no extrato não vira renda. Aplicações e resgates reconhecidos não viram gastos ou ganhos comuns. Uma transferência genérica sem identificação suficiente exige sua conferência.

## 3. Importar a fatura do cartão

1. Use o arquivo completo da fatura. Há leitores específicos para PDF Nubank (área **Transações**) e Mercado Pago (área **Detalhes de consumo**). Para outros layouts, use uma exportação CSV/OFX compatível; não presuma que todo PDF de fatura seja reconhecido.
2. Abra o mesmo caminho de importação e confira **Fatura de cartão**.
3. Escolha o cartão já cadastrado e o **mês de vencimento da fatura**, que pode ser diferente do mês da compra. Confira o vencimento mesmo quando o app o preencher pelo PDF.
4. Confira a opção **Compras aparecem como valores positivos** com base em uma compra real do arquivo.
5. Revise compras, parcelas e valores antes de confirmar. Pagamentos, créditos/estornos em revisão, saldo anterior e demonstrativos de parcelas futuras não devem ser cadastrados como novas compras. Linhas não selecionáveis precisam de tratamento separado; não compense diferenças inventando despesas ou receitas.
6. Confirme a importação. Depois de efetivamente pagar, abra **Gastos → Cartão**, escolha o mês e use **Registrar pagamento** na fatura correspondente. Informe a data real e o valor pago, inclusive em pagamento parcial.

Cada parcela importada registra o valor apresentado naquela fatura. O importador não cria automaticamente as parcelas dos próximos meses. Se você já cadastrou manualmente a compra inteira parcelada, confira se a parcela foi marcada como duplicada; se não foi, deixe essa linha desmarcada. Mantenha uma estratégia por compra: cronograma manual completo ou parcelas importadas das faturas.

## 4. Evitar gastos duplicados

A regra principal é: **a compra pertence ao cartão; o pagamento da fatura pertence à baixa daquela fatura**.

| Situação | Como proceder |
| --- | --- |
| Compra já importada pela fatura | Não a cadastre novamente em Contas gerais. |
| Débito de pagamento da fatura no extrato da conta | Deixe fora da importação de despesas comuns; registre o pagamento na própria fatura. |
| Pagamento de fatura já registrado | Não registre a mesma baixa novamente. Confira a lista de pagamentos da fatura. |
| Mesmo arquivo importado outra vez | Mantenha as duplicatas reconhecidas fora; confirme somente registros realmente novos. |
| Extratos com períodos sobrepostos | Confira os dias repetidos. IDs, conta, data, descrição e valor ajudam na identificação, mas arquivos com descrições alteradas ou sem identificação da conta exigem revisão. |
| Compra ou reserva já cadastrada manualmente | Compare com a prévia e desmarque uma segunda representação do mesmo movimento. |

**Exemplo:** compras de 200 e 100 reais na fatura representam 300 reais de consumo. O pagamento de 300 reais baixa essa fatura e aparece no fluxo de caixa; não é uma terceira compra, que elevaria o consumo para 600 reais.

A Home mostra perspectivas diferentes: **Saídas pagas** acompanha saídas efetivas, incluindo pagamentos de fatura pela data em que ocorreram; **gastos por categoria** inclui compras do cartão pelo mês da fatura e despesas diretas. Não some as duas medidas como se fossem despesas distintas. Meses de consumo e pagamento podem ser diferentes.

O reconhecimento de duplicatas não compara documentos de forma infalível: se o banco mudou a descrição, a data ou a forma de apresentar a operação, você precisa conferir a prévia.

## 5. Acompanhar a reserva de emergência

Abra **Gastos → Reserva**. A conta é:

**Aportes + rendimentos − resgates liquidados = variação registrada da reserva.**

O app usa movimentos liquidados até o mês escolhido, incluindo o histórico anterior. Pendências e movimentos futuros não aumentam o valor. O histórico listado na tela corresponde ao mês selecionado.

- **Aporte:** dinheiro colocado na reserva.
- **Resgate:** dinheiro retirado da reserva.
- **Rendimento:** ganho ou perda informado no documento ou cadastrado por você.

Descrições como **Aplicação no Meu Porquinho**, **Resgate da Caixinha** e **Rendimento líquido da Caixinha** podem ser reconhecidas automaticamente. Uma descrição genérica como **Aplicação RDB** identifica uma aplicação, mas não necessariamente a sua reserva. Se necessário, abra o lançamento em **Atividades**, escolha **Área → Reserva de emergência** e ajuste o **Tipo do movimento**. A classificação não descobre a finalidade de cada porquinho; confira se os registros pertencem à reserva que quer acompanhar e desmarque os de outros objetivos na prévia.

Para um movimento que não esteja no extrato, use **Adicionar movimento** e informe descrição, data, valor, tipo e status correto. Não repita manualmente um aporte, resgate ou rendimento que já foi importado.

**Começando com uma reserva que já existia:** você pode registrar um aporte manual chamado **Saldo inicial da reserva**, com o saldo na data anterior à primeira importação. A partir daí, importe somente os movimentos posteriores. Se depois quiser trazer o histórico anterior completo, ajuste/remova esse saldo inicial antes para não contar o mesmo dinheiro duas vezes.

Exemplo: reserva inicial de 1.000 reais, aporte de 200, resgate de 50 e rendimento de 2 resultam em 1.152 reais registrados.

O app não consulta o saldo real do porquinho. Se o documento não mostra o rendimento, ele não será calculado automaticamente. Compare periodicamente com o banco; a exatidão depende do saldo inicial e dos movimentos informados. Não lance resgate como salário nem aporte como despesa comum.

## 6. Rotina sugerida para cada mês

1. Importe o extrato final de cada conta e a fatura de cada cartão, conferindo cartão, período e mês de vencimento.
2. Revise a prévia, especialmente transferências próprias, pagamentos de fatura e duplicatas.
3. Registre na fatura somente os pagamentos efetivamente realizados e ainda não cadastrados.
4. Confira Início e os gráficos. Toque na pizza para organizar categorias; crie categorias ou atribua as existentes aos gastos sem classificação.
5. Confira a reserva e registre apenas movimentos/rendimentos que ainda estejam faltando.
6. Use **Dinheiro físico** para movimentos em espécie que não estejam representados nos arquivos importados.
7. Exporte uma cópia local ao encerrar o mês. Restaurar uma cópia substitui os registros atuais; não é uma importação que soma períodos.

A atualização oficial mantém seus registros locais. A limpeza realizada a pedido do usuário foi uma ação específica no aparelho, não um comportamento automático desta versão.
