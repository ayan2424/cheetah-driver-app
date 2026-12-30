import 'package:cheetah_driver_app/models/parcel_model.dart';
import 'package:cheetah_driver_app/utils/constants.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('store review supersedes stale cash instructions and delivery', () {
    final p = ParcelModel.fromJson({
      'status': 'Out for Delivery',
      'payment_status': 'COD',
      'store_review': true,
      'cod_amount': '20.00',
      'amount': '20.00',
    });
    expect(p.isOutForDelivery, isFalse);
    expect(p.codDue, 0);
    expect(p.paymentInstruction, contains('dispatch'));
  });

  test('parses parcel and COD statistics returned by the driver API', () {
    final parcel = ParcelModel.fromJson({
      'id': '42',
      'tracking_number': 'CH-42',
      'sender_name': 'Sender',
      'receiver_name': 'Receiver',
      'receiver_phone': '03001234567',
      'receiver_address': 'Karachi',
      'status': 'Out for Delivery',
      'payment_status': 'COD',
      'cod_settled': 0,
      'amount': '1250.50',
      'origin_branch_name': 'Central Hub',
      'created_at': '2026-08-02 10:00:00',
    });
    final stats = ParcelStats.fromJson({
      'out_for_delivery': '2',
      'in_transit': 3,
      'delivered_today': 1,
      'cod_total': '2500.75',
    });

    expect(parcel.id, 42);
    expect(parcel.amount, 1250.50);
    expect(parcel.status, 'Out for Delivery');
    expect(parcel.isCod, isTrue);
    expect(stats.outForDelivery, 2);
    expect(stats.codTotal, 2500.75);
  });

  test('uses safe defaults for incomplete API data', () {
    final parcel = ParcelModel.fromJson({});
    final stats = ParcelStats.fromJson({});

    expect(parcel.id, 0);
    expect(parcel.status, 'Pending');
    expect(stats.codTotal, 0.0);
    expect(parcel.isCod, isFalse);
  });

  test(
    'keeps delivered Unpaid parcels out of the rider cash settlement flow',
    () {
      final parcel = ParcelModel.fromJson({
        'payment_status': 'Unpaid',
        'status': 'Delivered',
        'cod_settled': 0,
      });

      expect(parcel.isCod, isFalse);
      expect(parcel.isDelivered, isTrue);
      expect(parcel.codSettled, isFalse);
      expect(
        parcel.paymentInstruction,
        'Sender invoice pending — do not collect',
      );
    },
  );

  test('COD due prefers cod_amount, then expected_cash, then amount', () {
    // cod_amount is the money-core source of truth; expected_cash is
    // only its server derivation (Astra H08).
    final withExpected = ParcelModel.fromJson({
      'payment_status': 'COD',
      'amount': '1000',
      'cod_amount': '900',
      'expected_cash': '950.50',
    });
    expect(withExpected.codDue, 900);
    final expectedOnly = ParcelModel.fromJson({
      'payment_status': 'COD',
      'amount': '1000',
      'expected_cash': '950.50',
    });
    expect(expectedOnly.codDue, 950.50);
    final legacy = ParcelModel.fromJson({
      'payment_status': 'COD',
      'amount': '1000',
    });
    expect(legacy.codDue, 1000);
    final prepaid = ParcelModel.fromJson({
      'payment_status': 'Paid',
      'amount': '1000',
      'cod_amount': '900',
    });
    expect(prepaid.codDue, 0.0);
  });

  test('reads Smart Route stop from Enterprise and Lite field names', () {
    final enterprise = ParcelModel.fromJson({
      'status': 'Out for Delivery',
      'route_sequence': '3',
      'leg_km': '2.4',
      'receiver_latitude': '24.8608',
      'receiver_longitude': '67.0011',
    });
    expect(enterprise.routeSequence, 3);
    expect(enterprise.routeLegKm, 2.4);
    expect(enterprise.hasReceiverCoordinates, isTrue);
    expect(enterprise.isOutForDelivery, isTrue);

    final lite = ParcelModel.fromJson({
      'status': 'In Transit',
      'route_order': 1,
      'distance_from_prev_km': '0.8',
      'receiver_latitude': '0',
      'receiver_longitude': '0',
    });
    expect(lite.routeSequence, 1);
    expect(lite.routeLegKm, 0.8);
    // 0,0 is not a real destination.
    expect(lite.hasReceiverCoordinates, isFalse);
    expect(lite.canStartDelivery, isTrue);
  });

  test('status actions follow the server transition map', () {
    ParcelModel withStatus(String status) =>
        ParcelModel.fromJson({'status': status});
    expect(withStatus('Pending').canPickUp, isTrue);
    expect(withStatus('Pending').canStartDelivery, isFalse);
    expect(withStatus('Picked Up').canStartDelivery, isTrue);
    expect(withStatus('Out for Delivery').canStartDelivery, isFalse);
    expect(withStatus('Returned').isTerminal, isTrue);
    expect(withStatus('Cancelled').isTerminal, isTrue);
    expect(withStatus('Delivered').isTerminal, isTrue);
  });

  test('cash in hand uses counted cash, not the legacy amount mirror', () {
    final partial = ParcelModel.fromJson({
      'payment_status': 'COD',
      'status': 'Delivered',
      'amount': '1000',
      'cod_amount': '1000',
      'expected_cash': '1000',
      'cash_collected': '800',
    });
    expect(partial.cashInHand, 800);
    final pending = ParcelModel.fromJson({
      'payment_status': 'COD',
      'status': 'Out for Delivery',
      'expected_cash': '950',
    });
    expect(pending.cashInHand, 950);
  });

  test('AppConstants resolves base and endpoint URLs with trailing slash', () {
    // Default build must never point at the vendor demo server.
    expect(AppConstants.baseUrl.contains('creatsify'), isFalse);
    expect(AppConstants.baseUrl.endsWith('/'), isTrue);
    expect(AppConstants.apiUrl, '${AppConstants.baseUrl}api/v1/driver/');
    expect(AppConstants.pickerApiUrl, '${AppConstants.baseUrl}api/v1/picker/');
    // Placeholder build is not "configured" and says why.
    expect(AppConstants.isServerConfigured, isFalse);
    expect(AppConstants.serverConfigError, isNotNull);
  });
}
