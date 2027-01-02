import '../models/parcel_model.dart';

List<ParcelModel> orderedStops(Iterable<ParcelModel> result) {
  final sorted = result.toList();
  // Today's planned route first: active stops in Smart Route order,
  // then unplanned active parcels, then terminal history. Stable for
  // parcels without a route (server order is preserved).
  int rank(ParcelModel p) {
    if (p.isTerminal) return 2;
    return p.routeSequence != null ? 0 : 1;
  }

  final indexed = sorted.asMap().entries.toList()
    ..sort((a, b) {
      final byRank = rank(a.value).compareTo(rank(b.value));
      if (byRank != 0) return byRank;
      final seqA = a.value.routeSequence;
      final seqB = b.value.routeSequence;
      if (!a.value.isTerminal && seqA != null && seqB != null && seqA != seqB) {
        return seqA.compareTo(seqB);
      }
      return a.key.compareTo(b.key);
    });
  return indexed.map((e) => e.value).toList();
}
