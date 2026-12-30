import 'package:cheetah_driver_app/utils/location_policy.dart';
import 'package:cheetah_driver_app/models/parcel_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  sampleTests();
  test('a single zero axis is a valid receiver pin', () {
    for (final pair in [
      [0, 30],
      [51, 0],
      [-90, 180],
    ]) {
      final parcel = ParcelModel.fromJson({
        'receiver_latitude': pair.first.toString(),
        'receiver_longitude': pair.last,
      });
      expect(parcel.hasReceiverCoordinates, isTrue, reason: pair.toString());
    }
  });

  test('unusable or incomplete receiver pins use address fallback', () {
    for (final pair in [
      [0, 0],
      [91, 60],
      [40, -181],
      [null, 20],
      [double.nan, 3],
    ]) {
      expect(
        ParcelModel.fromJson({
          'receiver_latitude': pair.first,
          'receiver_longitude': pair.last,
        }).hasReceiverCoordinates,
        isFalse,
      );
    }
  });
}

void sampleTests() {
  final now = DateTime.utc(2026, 12, 30, 12);
  bool usable({
    double lat = 0,
    double lng = 10,
    int seconds = 0,
    bool mock = false,
    bool delivery = false,
    double accuracy = 10,
  }) => usableLocationSample(
    latitude: lat,
    longitude: lng,
    accuracy: accuracy,
    sampledAt: now.subtract(Duration(seconds: seconds)),
    now: now,
    isMocked: mock,
    delivery: delivery,
  );
  test('live location and handover reject bad device samples', () {
    expect(usable(), isTrue);
    expect(usable(lat: 10, lng: 0), isTrue);
    expect(usable(lng: 0), isFalse);
    expect(usable(lng: 0.000000001), isFalse);
    expect(usable(lat: double.infinity), isFalse);
    expect(usable(lat: 91), isFalse);
    expect(usable(lng: -181), isFalse);
    expect(usable(mock: true), isFalse);
    expect(usable(accuracy: double.nan), isFalse);
    expect(usable(accuracy: -1), isFalse);
    expect(usable(seconds: 601), isFalse);
    expect(usable(seconds: 600), isTrue);
    expect(usable(seconds: -60), isFalse);
    expect(usable(seconds: 31, delivery: true), isFalse);
    expect(usable(seconds: 30, delivery: true), isTrue);
  });
}
