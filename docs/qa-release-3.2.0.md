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

Validação no Android conectado em 18/12/2026, com dados fictícios e posterior limpeza total autorizada:

- [x] Instalado o APK oficial 3.2.0+11 por USB, sobre a versão oficial anterior, com mesmo pacote e assinatura.
- [x] Inspeção visual de Início, Reserva, gráficos e histórico vazio, sem acesso a carteira por ativo, notas ou leitura de prints.
- [x] CSV fictício importado pela interface: ganhos 1.000,00 e gastos 100,00; líquido 900,00. Aporte de 200,00, resgate de 50,00 e rendimento de 2,00 compuseram somente a reserva (152,00).
- [x] Gráficos de caixa e categorias confirmaram somente o ganho/gasto mensal, sem inflar o consumo com a reserva.
- [x] Reinício preservou os dados fictícios; nova importação reconheceu os cinco registros como duplicados e desabilitou a confirmação.
- [x] Aporte manual de 25,00 elevou a reserva a 177,00 e manteve o usuário na tela da reserva; exclusão individual confirmada retornou a 152,00.
- [x] Privacidade ocultou a reserva; troca de mês e retorno respeitaram o período; cartões e faturas continuaram acessíveis.
- [x] Sem falha fatal no processo consultado no Android.
- [x] Release estável publicada em https://github.com/marian4cost/gest-o-gastos/releases/tag/v3.2.0, com APK assinado e manifesto de atualização. SHA-256 dos downloads públicos conferido; manifesto latest idêntico ao gerado.
- [x] Atualizador do app instalado confirmou “Você já está na versão mais recente.”, sem erro de limite do GitHub.
- [x] Limpeza final executada com sucesso no armazenamento do app: lançamentos, cartões, compras, pagamentos, reserva, perfil e preferências anteriores removidos. Histórico de novembro e dezembro visualmente vazio; reserva e Home zeradas.
- [x] Removidas as pastas identificadas de cópias do próprio app (migração 2.2.1 e atualizações 2.2.2/3.0.0/3.1.0/3.1.1/3.1.2) e o CSV/pasta de QA desta rodada. Somente o pacote oficial permaneceu instalado.
- [x] App deixado aberto em Início, dezembro de 2026, pronto para novos registros.

A limpeza foi concluída após o usuário confirmar que `Validacao-Gastos.xlsx` também era um arquivo de QA e autorizar sua exclusão. A planilha foi removida do celular, e a verificação final não encontrou arquivos ou pastas com o nome do app em Downloads (até dois níveis). Os dados do aplicativo permanecem zerados.

APK: 64.732.873 bytes; SHA-256 `7a8c81c303186ab854ea59be463d78706c75efa1023330ec5c8f3898015d8703`. Certificado oficial SHA-256 `4469ab6a10017c4c2d6764e61dd8f1be7655b470c90c2306485b0741b5bbeed7`. Suporte a arm64-v8a, armeabi-v7a e x86_64.

A limpeza total deste atendimento é uma ação explícita no aparelho do usuário; não existe rotina de apagar os dados de outros usuários ao atualizar. Arquivos originais de extratos fora do app não fazem parte da limpeza.
