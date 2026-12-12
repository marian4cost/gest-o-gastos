import 'nubank_invoice.dart';

enum StatementDocumentKind { account, invoice, unknown }

/// Only explicit document headings decide the source; a bill payment in a
/// checking-account statement is never evidence of the individual purchases.
StatementDocumentKind identifyStatementDocument(String text) {
  if (isNubankInvoice(text)) return StatementDocumentKind.invoice;
  final normalized = text
      .toLowerCase()
      .replaceAll(RegExp('[áàãâä]'), 'a')
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[íìîï]'), 'i')
      .replaceAll(RegExp('[óòõôö]'), 'o')
      .replaceAll(RegExp('[úùûü]'), 'u')
      .replaceAll('ç', 'c');
  final value = normalized.replaceAll(RegExp(r'\s+'), ' ');
  if (RegExp(
    r'^\s*(?:fatura (?:do|de) cartao|resumo da fatura)\b',
    multiLine: true,
  ).hasMatch(normalized)) {
    return StatementDocumentKind.invoice;
  }
  if (value.contains('<ccstmtrs') || value.contains('<ccacctfrom')) {
    return StatementDocumentKind.invoice;
  }
  if (value.contains('<stmtrs') ||
      RegExp(r'saldo (inicial|final|por transacao|do dia)').hasMatch(value) ||
      RegExp(r'extrato (da|de) conta').hasMatch(value) ||
      (value.contains('total de entradas') &&
          value.contains('total de saidas'))) {
    return StatementDocumentKind.account;
  }
  if (RegExp(r'(resumo|total) (da|desta) fatura').hasMatch(value) ||
      RegExp(r'fatura (do|de) cartao').hasMatch(value)) {
    return StatementDocumentKind.invoice;
  }
  return StatementDocumentKind.unknown;
}
