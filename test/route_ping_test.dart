import 'package:cheetah_driver_app/models/parcel_model.dart';
import 'package:cheetah_driver_app/utils/ping_queue.dart';
import 'package:cheetah_driver_app/utils/route_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2027);
  test('latest failed ping is consumed once, never out of order', () {
    final q = PingQueue<int>();
    q.put(2, now, 1);
    q.put(1, now.subtract(const Duration(seconds: 1)), 1);
    expect(q.take(now.add(const Duration(seconds: 30)), 1), 2);
    expect(q.take(now, 1), isNull);
  });
  test('discard stale, future, stopped and previous-session pings', () {
    final q = PingQueue<int>();
    for (final age in [-1, 31, 600]) {
      q.put(1, now.subtract(Duration(seconds: age)), 1);
      expect(q.take(now, 1), isNull);
    }
    q.put(1, now, 1);
    expect(q.take(now, 2), isNull);
    q.put(1, now, 1);
    q.clear();
    expect(q.take(now, 1), isNull);
  });
  test(
    'both route fields sort active stops before unplanned work and stable history',
    () {
      ParcelModel make(String status, String field, int? seq) =>
          ParcelModel.fromJson({'status': status, field: seq});
      final a = make('Delivered', 'route_order', 3);
      final b = make('Out for Delivery', 'route_order', null);
      final c = make('Out for Delivery', 'route_sequence', 2);
      final d = make('Out for Delivery', 'route_order', 1);
      final e = make('Delivered', 'route_sequence', 1);
      final f = make('Out for Delivery', 'route_sequence', 2);
      expect(orderedStops([a, b, c, d, e, f]), [d, c, f, b, a, e]);
      expect(orderedStops([]), isEmpty);
    },
  );
}
