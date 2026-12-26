import 'dart:async';

import 'package:cheetah_driver_app/models/parcel_model.dart';
import 'package:cheetah_driver_app/utils/money_format.dart';
import 'package:cheetah_driver_app/utils/offline_retry.dart';
import 'package:cheetah_driver_app/utils/shift_summary.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regression tests for the Astra audit High findings fixed in the
/// app: H08 (explicit COD zero), H09 (cash rounding), H10 (shift
/// summary from server stats), H11 (offline retry wake-up) and
/// H12 (server-wide active-delivery state).
void main() {
  test(
    'shift date, currency and a server stop override stale loaded pages',
    () {
      final stats = ParcelStats.fromJson({
        'shift_date': '2026-12-25',
        'currency_code': 'USD',
        'out_for_delivery': 0,
      });
      expect(stats.shiftDate, '2026-12-25');
      expect(stats.currencyCode, 'USD');
      expect(stats.hasActiveCount, isTrue);
      expect(
        hasActiveOutForDelivery(
          serverOutForDeliveryCount: stats.outForDelivery,
          loadedParcels: [
            ParcelModel.fromJson({'status': 'Out for Delivery'}),
          ],
        ),
        isFalse,
      );
      expect(formatMoney(12.60, 'JPY'), 'JPY 12.60');
    },
  );
  group('H08 explicit COD zero never becomes a cash demand', () {
    test('cod_amount 0 with positive amount mirror collects nothing', () {
      final parcel = ParcelModel.fromJson({
        'payment_status': 'COD',
        'is_cod': 1,
        'amount': '5',
        'cod_amount': '0',
        // Older servers derived a positive expected_cash mirror here.
        'expected_cash': '5',
      });
      expect(parcel.codDue, 0.0);
      expect(parcel.cashInHand, 0.0);
      expect(parcel.paymentInstruction, 'COD — no cash to collect');
    });

    test('numeric zero and zero expected_cash also stay zero', () {
      final parcel = ParcelModel.fromJson({
        'payment_status': 'COD',
        'amount': 5,
        'cod_amount': 0,
        'expected_cash': 0,
      });
      expect(parcel.codDue, 0.0);
    });

    test('missing/null split fields keep the legacy amount fallback', () {
      final missing = ParcelModel.fromJson({
        'payment_status': 'COD',
        'amount': '1000',
      });
      expect(missing.codDue, 1000);
      // Pre-migration servers send JSON null for the split columns.
      final nullSplit = ParcelModel.fromJson({
        'payment_status': 'COD',
        'amount': '1000',
        'cod_amount': null,
        'expected_cash': '1000',
      });
      expect(nullSplit.codDue, 1000);
    });

    test('positive cod_amount is collected exactly, decimals kept', () {
      final parcel = ParcelModel.fromJson({
        'payment_status': 'COD',
        'amount': '1000',
        'cod_amount': '12.60',
        'expected_cash': '12.60',
      });
      expect(parcel.codDue, 12.60);
      expect(parcel.paymentInstruction, 'COD — collect from receiver');
    });
  });

  group('H09 currency-aware money formatting', () {
    test('decimal currency keeps cents: 12.60 never becomes 13', () {
      expect(formatMoney(12.60, 'USD'), 'USD 12.60');
      expect(formatMoney(0, 'PKR'), 'PKR 0.00');
      expect(formatMoneyAmount(1250.5, 'EUR'), '1250.50');
    });

    test('zero-decimal currencies use whole units', () {
      expect(formatMoney(1200, 'JPY'), 'JPY 1200');
      expect(formatMoney(45000, 'krw'), 'krw 45000');
      expect(currencyDecimalPlaces('VND'), 0);
    });

    test('three-decimal currencies keep thousandths', () {
      expect(formatMoney(1.234, 'KWD'), 'KWD 1.234');
      expect(currencyDecimalPlaces('BHD'), 3);
    });

    test('unknown labels fall back to two decimals, NaN renders zero', () {
      expect(formatMoney(9.9, 'Rs'), 'Rs 9.90');
      expect(formatMoney(double.nan, 'USD'), 'USD 0.00');
      expect(formatMoney(9.9, ''), 'USD 9.90');
    });
  });

  group('H10 shift handover uses server-wide stats only', () {
    ParcelStats statsFrom(Map<String, dynamic> json) =>
        ParcelStats.fromJson(json);

    test('cash and delivered count come from stats, exact decimals', () {
      final summary = buildShiftHandoverSummary(
        companyName: 'Cheetah',
        appName: 'Cheetah Driver',
        riderName: 'Rider',
        branchName: 'Main Hub',
        date: '2026-12-26',
        currencyCode: 'USD',
        stats: statsFrom({
          'out_for_delivery': 1,
          'in_transit': 0,
          'delivered_today': 7,
          'cod_total': '112.60',
        }),
      );
      expect(summary, contains('*Delivered Today:* 7'));
      expect(summary, contains('*COD Cash In Hand (unsettled):* USD 112.60'));
      // Not COD-only, so it must not claim to be.
      expect(summary, isNot(contains('COD Delivered Parcels')));
      // Optional server fields absent: lines omitted, not guessed
      // from loaded rows.
      expect(summary, isNot(contains('Pending Settlement')));
      expect(summary, isNot(contains('Carried From Earlier')));
    });

    test('optional COD shift fields appear when the server sends them', () {
      final summary = buildShiftHandoverSummary(
        companyName: 'Cheetah',
        appName: 'Cheetah Driver',
        riderName: 'Rider',
        branchName: 'Main Hub',
        date: '2026-12-26',
        currencyCode: 'USD',
        stats: statsFrom({
          'out_for_delivery': 0,
          'in_transit': 0,
          'delivered_today': 7,
          'cod_total': '112.60',
          'cod_delivered_today': 5,
          'cod_unsettled_count': 3,
          'cod_cash_collected_today': '62.60',
          'cod_carried_balance': '50.00',
        }),
      );
      expect(summary, contains('*COD Delivered Today:* 5'));
      expect(summary, contains('*COD Cash Collected Today:* USD 62.60'));
      expect(
        summary,
        contains('*Carried From Earlier Days (unsettled):* USD 50.00'),
      );
      expect(summary, contains('*Pending Settlement:* 3 parcels'));
    });

    test('stats parser keeps absent optional fields null', () {
      final stats = statsFrom({'cod_total': '10'});
      expect(stats.codUnsettledCount, isNull);
      expect(stats.codDeliveredToday, isNull);
      expect(stats.codCashCollectedToday, isNull);
      expect(stats.codCarriedBalance, isNull);
    });
  });

  group('H11 offline retry wake-up scheduling', () {
    final now = DateTime.utc(2026, 12, 26, 12);

    test(
      'transient failure retries on a stable network without a poll',
      () async {
        final alarm = RetryAlarm();
        addTearDown(alarm.cancel);
        final recovered = Completer<void>();
        var attempts = 0;
        Future<void> upload() async {
          attempts++;
          if (attempts == 1) {
            final start = DateTime.now().toUtc();
            alarm.schedule(
              [
                {
                  'sync_state': 'pending',
                  'next_retry_at': start
                      .add(const Duration(milliseconds: 20))
                      .toIso8601String(),
                },
              ],
              upload,
              now: start,
            );
            return;
          }
          recovered.complete();
        }

        await upload();
        await recovered.future.timeout(const Duration(seconds: 2));
        expect(attempts, 2);
      },
    );

    test('earliest future backoff wins', () {
      final delay = retryWakeUpDelay([
        {
          'sync_state': 'pending',
          'next_retry_at': now
              .add(const Duration(minutes: 5))
              .toIso8601String(),
        },
        {
          'sync_state': 'pending',
          'next_retry_at': now
              .add(const Duration(minutes: 1))
              .toIso8601String(),
        },
      ], now: now);
      expect(delay, const Duration(minutes: 1));
    });

    test('failed, past-due and unscheduled items arm no timer', () {
      final delay = retryWakeUpDelay([
        {
          'sync_state': 'failed',
          'next_retry_at': now
              .add(const Duration(minutes: 1))
              .toIso8601String(),
        },
        {
          'sync_state': 'pending',
          'next_retry_at': now
              .subtract(const Duration(minutes: 1))
              .toIso8601String(),
        },
        {'sync_state': 'pending'},
      ], now: now);
      expect(delay, isNull);
    });

    test('corrupt far-future timestamp is capped, not parked for years', () {
      final delay = retryWakeUpDelay([
        {'sync_state': 'pending', 'next_retry_at': '9999-01-01T00:00:00Z'},
      ], now: now);
      expect(delay, const Duration(hours: 4));
    });
  });

  group('H12 active delivery judged server-wide', () {
    ParcelModel parcel(String status) =>
        ParcelModel.fromJson({'status': status});

    test('100 pending loaded + server active count starts sharing', () {
      final loaded = List.generate(100, (_) => parcel('Pending'));
      expect(
        hasActiveOutForDelivery(
          serverOutForDeliveryCount: 1,
          loadedParcels: loaded,
        ),
        isTrue,
      );
    });

    test('loaded active row is the fallback only when aggregate is absent', () {
      expect(
        hasActiveOutForDelivery(
          serverOutForDeliveryCount: null,
          loadedParcels: [parcel('Pending'), parcel('Out for Delivery')],
        ),
        isTrue,
      );
      expect(
        hasActiveOutForDelivery(
          serverOutForDeliveryCount: 0,
          loadedParcels: [parcel('Pending'), parcel('Delivered')],
        ),
        isFalse,
      );
    });
  });
}
