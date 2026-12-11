# QA da versão 3.1.1+9

Validação em 11/12/2026. A atualização adapta o PDF de fatura do cartão Mercado Pago; os extratos de conta continuam com seus leitores existentes.

## Automatização

- 191 testes Flutter passaram; análise estática sem problemas.
- Fatura quitada com compras, seções de cartão físico/virtual e pagamento impresso positivo.
- Ano das compras na virada dezembro/janeiro e mês definido pelo vencimento.
- Cabeçalhos e valores em linhas separadas, descrições com indicação de parcela e compras legítimas idênticas.
- Exclusão de resumos, subtotais, encargos demonstrativos e lançamentos futuros.
- Rejeição de subtotal divergente/ausente, data inválida, compra incompleta, valor ambíguo e vencimento ausente/conflitante antes da gravação.
- Importação preserva compras idênticas legítimas, exclui pagamentos e evita duplicatas na reimportação.
- Teste da interface confirma vencimento e sinal das compras mesmo quando há mais pagamentos que compras.
- Regressões de PDF Nubank, Inter e extrato de conta Mercado Pago incluídas na suíte completa.

## Celular Android

Os testes que gravam registros utilizaram uma instalação isolada com dados fictícios. O documento real serviu apenas para conferir a prévia, sem confirmar suas compras.

| Caso | Resultado observado |
| --- | --- |
| PDF real no leitor Android | Sete linhas conferidas individualmente com a referência privada: seis compras selecionáveis e um pagamento em revisão, com datas, descrições e valores corretos |
| Mês da fatura | Vencimento reconhecido, mesmo com compras do mês anterior |
| PDF fictício com duas seções | Seis compras gravadas em uma única fatura; nenhuma receita, despesa de conta ou pagamento adicional criado |
| Parcelamento impresso | Valor da parcela corrente registrado sem inventar parcelas futuras |
| Persistência após reinício | Seis compras mantidas no armazenamento local |
| Reimportação após reinício | Zero itens selecionados; confirmação desabilitada; ledger permaneceu igual |
| Inspeção visual | Prévia e confirmação conferidas no aparelho, sem sobreposição de conteúdo |

## APK e dados locais

APK oficial 3.1.1+9 validado com as arquiteturas arm64-v8a, armeabi-v7a e x86_64, identificador `com.marianacosta.gastos.app` e a mesma assinatura oficial. Instalado por USB sobre a versão 3.1.0, sem desinstalar o app oficial.

As cópias locais exportadas antes e depois foram comparadas integralmente e ficaram iguais: todas as coleções, IDs, datas, valores, categorias, cartões, compras, parcelas, pagamentos e investimentos foram preservados. Nenhum dado fictício foi inserido no aplicativo oficial.

A instalação de QA e a pasta de PDFs fictícios/temporários do aparelho foram removidas. Uma cópia local com os dados reais foi mantida, e o aplicativo oficial ficou na Home.

## Uso e limites

1. Abra **Perfil → Extratos → Importar extrato → Escolher extrato** e selecione a fatura PDF completa.
2. Selecione um cartão cadastrado ou toque em **Cadastrar cartão e continuar**. Cartão físico e virtual do mesmo documento compõem a mesma fatura selecionada.
3. Confira período, mês de vencimento, compras e itens em revisão; confirme somente o que deseja importar.
4. Registre a baixa do pagamento em **Gastos → Cartão**, na fatura correspondente. O pagamento mostrado no PDF não vira uma nova compra.

O leitor requer texto selecionável e subtotais consistentes nas seções de consumo. Não conecta ao banco, não busca cotação e não envia dados financeiros para servidores. Estornos/créditos ficam em revisão para conferência manual. Uma indicação de parcela no documento não reconstrói o cronograma completo da compra.

Este relatório e as fixtures contêm somente estrutura e resultados agregados; não incluem dados pessoais ou financeiros do documento fornecido.
