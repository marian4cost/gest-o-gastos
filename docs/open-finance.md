# Sincronização de cartões por Open Finance

O Pierre agrupa, em uma conexão por instituição, as contas e cartões que o cliente consente em compartilhar. A autorização acontece no ambiente da instituição financeira. O app usa esse acesso apenas para leitura e apresenta faturas, compras categorizadas e análises. A página do plano gratuito informa uma conexão bancária, que pode disponibilizar os cartões daquela instituição conforme a cobertura. [Conexões no Pierre](https://ajuda.pierre.finance/pt-BR/articles/16020739-o-que-e-open-finance) · [Faturas de cartões conectados](https://ajuda.pierre.finance/pt-BR/articles/17694947-como-ver-a-fatura-dos-seus-outros-cartoes) · [Planos do Pierre](https://lp.pierre.finance/ajuda)

## Fluxo proposto

1. **Conectar instituição.** O app solicita uma sessão temporária a um backend autenticado. Um integrador com suporte ao Open Finance abre a jornada de consentimento para contas, cartões, transações e faturas. As credenciais da integração ficam no backend. Cada conta no app pode ter várias conexões, conforme cobertura e contrato do integrador.
2. **Conferir a primeira sincronização.** O app mostra cartões descobertos, data da atualização e o vínculo entre cada cartão remoto e um cartão local. Os registros já cadastrados ou importados da planilha passam pela conciliação antes que uma compra possivelmente repetida entre no orçamento.
3. **Atualizar e conciliar.** Cada instituição, cartão, transação e fatura guarda o identificador remoto. Reprocessar a mesma atualização atualiza o registro correspondente. Compras usam o identificador da fatura do banco quando disponível. Pagamentos liquidam a fatura correspondente e entram no caixa pela data efetiva. Correspondências incertas aparecem numa fila de revisão.
4. **Analisar e gerenciar conexões.** A análise local usa os mesmos dados normalizados e oferece recortes por cartão, categorias, cobranças recorrentes e compromissos futuros. A tela de conexões mostra a última sincronização, falhas, renovação e opção de desconectar.

## Dependências para conexão real

A conexão exige uma instituição participante ou um integrador habilitado, uma aplicação configurada em sua plataforma, um backend autenticado implantado e consentimento do titular no banco. A Pluggy é um exemplo de integrador a avaliar pela cobertura dos bancos e cartões. Sua documentação prevê a emissão de um token temporário por um servidor com credenciais da aplicação. Os testes da conexão começariam em sandbox, antes de usar qualquer dado bancário real. [Banco Central](https://www.bcb.gov.br/meubc/faqs/s/open-finance) · [Autenticação e tokens da Pluggy](https://docs.pluggy.ai/en/docs/security/connect-tokens)
