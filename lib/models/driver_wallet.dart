import '../utils/money_format.dart';

/// Validate the whole response before replacing any visible commission totals.
class DriverWallet {
  final double pending;
  final double paid;
  final double earned;
  final double? rate;
  final List<Map> history;

  const DriverWallet._(
    this.pending,
    this.paid,
    this.earned,
    this.rate,
    this.history,
  );

  static int? _cents(Object? raw) {
    if (raw is! num && raw is! String) return null;
    final text = raw.toString();
    if (!RegExp(r'^[0-9]{1,12}(?:\.[0-9]{1,2})?$').hasMatch(text)) return null;
    final parts = text.split('.');
    return int.parse(parts.first) * 100 +
        (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  }

  static DriverWallet? parse(Object? data) {
    if (data is! Map || data['currency_code'] != 'USD') return null;
    final pending = _cents(data['pending_balance']);
    final paid = _cents(data['total_paid']);
    final earned = _cents(data['total_earned']);
    if (pending == null ||
        paid == null ||
        earned == null ||
        earned != pending + paid) {
      return null;
    }
    final rawRate = data['commission_rate'];
    final rate = rawRate == null ? null : parseCollectedUsd(rawRate.toString());
    if (rawRate != null && rate == null) return null;
    final rows = data['history'];
    if (rows is! List) return null;
    final history = <Map>[];
    for (final row in rows) {
      if (row is! Map || !const ['pending', 'paid'].contains(row['status'])) {
        return null;
      }
      final amount = parseCollectedUsd(row['amount'].toString());
      if (amount == null) return null;
      history.add({...row, 'amount': amount});
    }
    return DriverWallet._(
      pending / 100,
      paid / 100,
      earned / 100,
      rate,
      history,
    );
  }
}
