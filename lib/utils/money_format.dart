// Currency-aware money formatting for every cash instruction, total
// and message in the app (Astra H09).
//
// Cash amounts must never be rounded to whole units for display: a
// 12.60 collection communicated as "13" makes the rider demand the
// wrong cash. The number of fraction digits follows the ISO 4217
// minor unit of the currency instead: most currencies use 2, a few
// (JPY, KRW, ...) use 0 and a few (KWD, BHD, ...) use 3. Unknown or
// non-ISO labels fall back to 2, matching the server's money rounding.

/// ISO 4217 currencies with no minor unit.
const Set<String> _zeroDecimalCurrencies = {
  'BIF',
  'CLP',
  'DJF',
  'GNF',
  'ISK',
  'JPY',
  'KMF',
  'KRW',
  'PYG',
  'RWF',
  'UGX',
  'VND',
  'VUV',
  'XAF',
  'XOF',
  'XPF',
};

/// ISO 4217 currencies with three fraction digits.
const Set<String> _threeDecimalCurrencies = {
  'BHD',
  'IQD',
  'JOD',
  'KWD',
  'LYD',
  'OMR',
  'TND',
};

/// Fraction digits for [currencyCode] (case/whitespace tolerant).
int currencyDecimalPlaces(String currencyCode) {
  final code = currencyCode.trim().toUpperCase();
  if (_zeroDecimalCurrencies.contains(code)) return 0;
  if (_threeDecimalCurrencies.contains(code)) return 3;
  return 2;
}

/// Just the number, e.g. `12.60` for USD, `1200` for JPY,
/// `1.234` for KWD. Non-finite values render as zero rather than
/// leaking "NaN"/"Infinity" into a cash instruction.
String formatMoneyAmount(double amount, String currencyCode) {
  final safe = amount.isFinite ? amount : 0.0;
  final digits = currencyDecimalPlaces(currencyCode);
  // A fractional legacy balance must not become a different cash demand.
  if (digits == 0 && safe != safe.truncateToDouble()) {
    return safe.toStringAsFixed(2);
  }
  return safe.toStringAsFixed(digits);
}

/// Code + amount, e.g. `USD 12.60`. This is the one format used by
/// cash cards, the cash log, WhatsApp messages and the shift
/// handover so they can never disagree with the delivery form.
String formatMoney(double amount, String currencyCode) {
  final code = currencyCode.trim().isEmpty ? 'USD' : currencyCode.trim();
  return '$code ${formatMoneyAmount(amount, code)}';
}

/// USD ledger input. Reject ambiguous grouping and fractional cents.
double? parseCollectedUsd(String input) {
  final text = input.trim();
  if (!RegExp(r'^[0-9]{1,8}(?:\.[0-9]{1,2})?$').hasMatch(text)) {
    return null;
  }
  return double.tryParse(text);
}
