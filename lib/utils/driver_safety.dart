import 'dart:async';
import 'package:flutter/foundation.dart';

const returnReasons = {
  'refused': 'Receiver refused',
  'unavailable': 'Receiver unavailable',
  'address': 'Address problem',
  'other': 'Other reason',
};

String returnDescription(String code) {
  if (!returnReasons.containsKey(code)) throw ArgumentError.value(code);
  return '[return:$code]';
}

/// Uses only the existing consented delivery stream. No location is retained.
/// Hysteresis avoids repeatedly switching the UI near the motion threshold.
class DrivingGuard {
  final active = ValueNotifier<bool>(false);
  DateTime? _last;
  Timer? _expiry;

  void sample(double speed, double accuracy, DateTime at, DateTime now) {
    if (!speed.isFinite ||
        speed < 0 ||
        !accuracy.isFinite ||
        accuracy < 0 ||
        accuracy > 40 ||
        at.isAfter(now) ||
        now.difference(at) > const Duration(seconds: 15) ||
        (_last != null && !at.isAfter(_last!))) {
      return;
    }
    _last = at;
    if (speed >= 5) active.value = true;
    if (speed <= 1) active.value = false;
    _expiry?.cancel();
    // Don't trap a driver behind a stale fix if GPS is switched off.
    if (active.value) _expiry = Timer(const Duration(seconds: 90), reset);
  }

  void reset() {
    _expiry?.cancel();
    _last = null;
    active.value = false;
  }
}

final drivingGuard = DrivingGuard();
