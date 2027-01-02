/// Keep only the latest failed sample in memory for this sharing session.
/// Never persist a rider's trail or replay a backlog as live positions.
class PingQueue<T extends Object> {
  T? _sample;
  DateTime? _at;
  int? _owner;

  void put(T sample, DateTime captured, int owner) {
    if (_owner == owner && _at != null && captured.isBefore(_at!)) return;
    _sample = sample;
    _at = captured;
    _owner = owner;
  }

  T? take(DateTime now, int owner) {
    final sample = _sample;
    final at = _at;
    final sameOwner = owner == _owner;
    clear();
    if (!sameOwner || at == null) return null;
    final age = now.difference(at);
    if (age.isNegative || age > const Duration(seconds: 30)) return null;
    return sample;
  }

  void clear() {
    _sample = null;
    _at = null;
    _owner = null;
  }
}
