import 'package:cheetah_driver_app/models/driver_wallet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const wallet = {
    'currency_code': 'USD',
    'pending_balance': '3.50',
    'total_paid': 1.1,
    'total_earned': 4.60,
    'commission_rate': '0',
    'history': [
      {'amount': '3.50', 'status': 'pending'},
    ],
  };

  test('Driver wallet preserves zero and accepts matching cents', () {
    final parsed = DriverWallet.parse(wallet)!;
    expect(parsed.pending, 3.5);
    expect(parsed.rate, 0);
    expect(parsed.history.single['amount'], 3.5);
    expect(
      DriverWallet.parse({...wallet, 'commission_rate': null})!.rate,
      isNull,
    );
    expect(
      DriverWallet.parse({
        ...wallet,
        'total_paid': 0.1,
        'pending_balance': 0.2,
        'total_earned': 0.3,
        'history': [],
      }),
      isNotNull,
    );
  });

  test('Driver wallet rejects unverified balances and damaged history', () {
    for (final field in ['total_earned', 'total_paid', 'pending_balance']) {
      for (final raw in [
        null,
        -1,
        '3.555',
        '1,000',
        'NaN',
        double.infinity,
        88,
      ]) {
        expect(DriverWallet.parse({...wallet, field: raw}), isNull);
      }
    }
    for (final history in [
      null,
      [null],
      [
        {'amount': 'bad', 'status': 'paid'},
      ],
      [
        {'amount': 1, 'status': 'unknown'},
      ],
    ]) {
      expect(DriverWallet.parse({...wallet, 'history': history}), isNull);
    }
    expect(DriverWallet.parse({...wallet, 'currency_code': 'EUR'}), isNull);
    expect(DriverWallet.parse({...wallet, 'commission_rate': '-5'}), isNull);
  });
}
