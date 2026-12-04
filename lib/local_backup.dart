import 'dart:convert';

import 'package:flutter/services.dart';

/// Manual, local-file backup transport. Saving and restoring remain explicit
/// user actions through Android's document picker.
class LocalBackup {
  LocalBackup._();

  static const MethodChannel _channel = MethodChannel('gastos/backup');
  static const String _format = 'gestao-gastos-backup';
  static const int _version = 1;

  static Future<bool> exportLedger(Map<String, dynamic> ledger) async {
    final clean = _validateLedger(ledger);
    final document = jsonEncode({
      'format': _format,
      'version': _version,
      'ledger': clean,
    });
    return await _channel.invokeMethod<bool>('exportLedger', document) ?? false;
  }

  static Future<Map<String, dynamic>?> importLedger() async {
    final document = await _channel.invokeMethod<String>('importLedger');
    if (document == null) return null;
    final decoded = jsonDecode(document);
    if (decoded is! Map<String, dynamic> ||
        decoded['format'] != _format ||
        decoded['version'] != _version ||
        decoded['ledger'] is! Map<String, dynamic>) {
      throw const FormatException('O arquivo não é uma cópia compatível.');
    }
    return _validateLedger(
      Map<String, dynamic>.from(decoded['ledger'] as Map<String, dynamic>),
    );
  }

  static Map<String, dynamic> _validateLedger(Map<String, dynamic> ledger) {
    const keys = ['cards', 'entries', 'purchases', 'payments'];
    final result = <String, dynamic>{};
    for (final key in keys) {
      final value = ledger[key];
      if (value is! List || value.any((item) => item is! Map)) {
        throw FormatException('A lista "$key" está ausente ou inválida.');
      }
      result[key] = value
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    }

    final ids = <String>{};
    for (final key in keys) {
      for (final item in (result[key] as List).cast<Map<String, dynamic>>()) {
        final id = item['id'];
        if (id is! String || id.trim().isEmpty || !ids.add(id)) {
          throw FormatException(
            'Há um identificador ausente ou repetido em "$key".',
          );
        }
      }
    }

    final cards = (result['cards'] as List).cast<Map<String, dynamic>>();
    final cardIds = cards.map((card) => card['id'] as String).toSet();
    for (final card in cards) {
      _nonNegativeInteger(card['limit'], 'limite do cartão');
      _optionalDay(card['closingDay'], 'fechamento');
      _optionalDay(card['dueDay'], 'vencimento');
      if (card['name'] is! String || (card['name'] as String).trim().isEmpty) {
        throw const FormatException('Há um cartão sem nome.');
      }
    }

    for (final entry
        in (result['entries'] as List).cast<Map<String, dynamic>>()) {
      if (entry['kind'] != 'income' && entry['kind'] != 'expense') {
        throw const FormatException('Há um lançamento com tipo inválido.');
      }
      _date(entry['date'], 'data do lançamento');
      _positiveInteger(entry['amount'], 'valor do lançamento');
      if (entry['description'] is! String ||
          (entry['description'] as String).trim().isEmpty) {
        throw const FormatException('Há um lançamento sem descrição.');
      }
    }

    for (final purchase
        in (result['purchases'] as List).cast<Map<String, dynamic>>()) {
      if (!cardIds.contains(purchase['cardId'])) {
        throw const FormatException(
          'Há uma compra sem o cartão correspondente.',
        );
      }
      _date(purchase['date'], 'data da compra');
      _positiveInteger(purchase['amount'], 'valor da compra');
      _positiveInteger(purchase['count'], 'número de parcelas');
      _month(purchase['firstMonth'], 'primeira fatura');
      if (purchase['description'] is! String ||
          (purchase['description'] as String).trim().isEmpty) {
        throw const FormatException('Há uma compra sem descrição.');
      }
    }

    for (final payment
        in (result['payments'] as List).cast<Map<String, dynamic>>()) {
      if (!cardIds.contains(payment['cardId'])) {
        throw const FormatException(
          'Há um pagamento sem o cartão correspondente.',
        );
      }
      _month(payment['month'], 'mês da fatura');
      _date(payment['date'], 'data do pagamento');
      _positiveInteger(payment['amount'], 'valor do pagamento');
    }
    return result;
  }

  static void _positiveInteger(Object? value, String field) {
    if (value is! int || value <= 0) {
      throw FormatException('O campo "$field" deve ser um inteiro positivo.');
    }
  }

  static void _nonNegativeInteger(Object? value, String field) {
    if (value is! int || value < 0) {
      throw FormatException(
        'O campo "$field" deve ser um inteiro não negativo.',
      );
    }
  }

  static void _optionalDay(Object? value, String field) {
    if (value == null) return;
    if (value is! int || value < 1 || value > 31) {
      throw FormatException('O dia de $field deve estar entre 1 e 31.');
    }
  }

  static void _date(Object? value, String field) {
    if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      throw FormatException('O campo "$field" está inválido.');
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null || _formatDate(parsed) != value) {
      throw FormatException('O campo "$field" não contém uma data válida.');
    }
  }

  static void _month(Object? value, String field) {
    if (value is! String ||
        !RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(value)) {
      throw FormatException('O campo "$field" está inválido.');
    }
  }

  static String _formatDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
