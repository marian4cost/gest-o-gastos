# QA e mapa de uso — 3.2.0+11

O objetivo desta versão é acompanhar ganhos e gastos mensais, com um espaço simples para reserva de emergência. Foram removidos carteira por ativo, histórico de posições, notas de corretagem e leitura de prints/OCR. O leitor nativo de imagens e sua dependência também foram removidos.

## Mapa de uso

- **Início:** confira entradas recebidas, saídas pagas, faturas, evolução do caixa e gastos por categoria.
- **Atividades:** pesquise os lançamentos e filtre o tipo de movimento do mês.
- **Gastos → Contas gerais:** cadastre/edite receitas e despesas, ou selecione registros para excluir.
- **Gastos → Cartão:** cadastre cartões, confira compras e pagamentos de fatura.
- **Gastos → Reserva:** registre aportes, resgates e rendimentos da reserva de emergência. O valor é a variação dos movimentos liquidados até o mês escolhido, não uma consulta ao saldo do banco. Registre o histórico anterior para representar o valor inteiro da reserva. Pendências ficam visíveis, mas não entram no cálculo.
- **Editar lançamento → Área:** escolha Contas gerais ou Reserva de emergência para corrigir uma classificação. Movimentos antigos de outras aplicações continuam no histórico, fora do orçamento, sem oferecer gestão de carteira.
- **Perfil → Extratos:** importe conta/fatura em PDF com texto, OFX ou CSV e confira a prévia. Aplicações, resgates e transferências próprias identificadas continuam fora dos ganhos e gastos de consumo.
- **Pizza de gastos → Categorias:** organize os lançamentos sem categoria e crie categorias.
- **Perfil:** cópia local e atualizações. A atualização oficial mantém o armazenamento local, salvo limpeza expressamente solicitada pelo usuário no aparelho.

## Automatizado

- [x] Suíte completa: 179 testes passaram.
- [x] Análise estática sem problemas.
- [x] Navegação oferece Reserva e não expõe Carteira, Notas ou Importar prints.
- [x] Cadastro e edição da reserva persistem localmente; reclassificação para contas gerais funciona.
- [x] Aportes, resgates e rendimentos não inflam os ganhos/gastos do mês.
- [x] Variação da reserva respeita movimentos liquidados, perdas, meses anteriores e overrides de recorrência; pendências e meses futuros não entram.
- [x] Privacidade oculta valores da reserva.
- [x] Cópias locais antigas mantêm compatibilidade com os dados legados.
- [x] Regressões de extratos, faturas, duplicatas, categorias, transferências próprias e exclusão passaram na suíte completa.

## Celular e publicação

Pendente de execução: instalação assinada, importação/reimportação fictícia, navegação e reserva no aparelho, persistência após reinício, limpeza total autorizada, publicação e verificação do atualizador.

A limpeza total deste atendimento é uma ação explícita no aparelho do usuário; não existe rotina de apagar os dados de outros usuários ao atualizar. Arquivos originais de extratos fora do app não fazem parte da limpeza.
