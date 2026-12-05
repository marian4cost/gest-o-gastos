# QA de exclusão na v2.2.2

A pilha usa registros fictícios e testa apenas a exclusão nas abas **Lançamentos** e **Cartões**. Execute com `flutter test --no-pub test/record_deletion_test.dart`.

| Cenário | Resultado esperado |
| --- | --- |
| Cancelar exclusão individual | O item permanece na lista e o armazenamento fica idêntico. |
| Confirmar exclusão individual | Só o lançamento ou o cartão sem vínculos escolhido é removido. |
| Reabrir o app | A exclusão de um lançamento continua aplicada após recarregar os dados locais. |
| Selecionar alguns itens | Marcar e limpar a seleção não apaga dados. Confirmar apaga somente os itens marcados. |
| Selecionar tudo em Lançamentos | Apenas os registros exibidos no mês entram na seleção. Lançamentos avulsos de outros meses são preservados. |
| Cancelar exclusão em lote | A lista e os registros salvos ficam idênticos. |
| Selecionar tudo em Cartões | Só cartões sem compras ou pagamentos são selecionados; os demais e seus vínculos são preservados. |
| Tentar excluir um cartão vinculado | O app explica o bloqueio e mantém o cartão e os registros da fatura. |
| Excluir um lançamento recorrente | O diálogo avisa que todas as ocorrências serão removidas, inclusive ao excluir pelo mês futuro. |
| Falha de gravação | O app informa a falha, deixa o item na lista e preserva o conteúdo salvo. |
| Exclusão pelo formulário existente | A confirmação do formulário continua funcionando. |

Execução na v2.2.2 em 5 de dezembro de 2026. Os 12 testes passaram e a análise dos arquivos alterados ficou sem problemas.
