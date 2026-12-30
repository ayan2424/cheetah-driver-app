import 'package:flutter_test/flutter_test.dart';
import 'package:cheetah_driver_app/utils/driver_safety.dart';

void main() {
  final now = DateTime.utc(2026, 12, 31);
  test('only fresh and accurate movement triggers the driving guard', () {
    final gate = DrivingGuard();
    for (final bad in [double.nan, -1.0, double.infinity, 2.0]) {
      gate.sample(bad, 5, now, now);
      expect(gate.active.value, isFalse);
    }
    gate.reset();
    gate.sample(10, 70, now, now);
    gate.sample(10, 5, now.subtract(const Duration(minutes: 2)), now);
    expect(gate.active.value, isFalse);
    gate.sample(6, 5, now, now);
    expect(gate.active.value, isTrue);
    gate.reset();
    expect(gate.active.value, isFalse);
  });
  test('older, unknown and brief slow readings cannot clear motion', () {
    final gate = DrivingGuard();
    gate.sample(8, 4, now, now);
    gate.sample(-1, 4, now, now);
    gate.sample(0, 4, now.subtract(const Duration(seconds: 1)), now);
    gate.sample(2, 4, now, now);
    expect(gate.active.value, isTrue);
    gate.sample(
      0,
      5,
      now.add(const Duration(seconds: 1)),
      now.add(const Duration(seconds: 1)),
    );
    expect(gate.active.value, isFalse);
  });
  test('return reasons use stable codes with no personal data', () {
    expect(
      returnReasons.keys,
      containsAll(['refused', 'unavailable', 'address', 'other']),
    );
    expect(returnDescription('refused'), '[return:refused]');
    expect(() => returnDescription(''), throwsArgumentError);
  });
}
