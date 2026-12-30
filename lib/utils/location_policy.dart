/// Check at capture time. Offline evidence may legitimately sync much later.
/// A device mock flag can reject a sample but cannot establish authenticity.
bool usableLocationSample({
  required double latitude,
  required double longitude,
  required double accuracy,
  required bool isMocked,
  required DateTime sampledAt,
  required DateTime now,
  required bool delivery,
}) {
  if (isMocked ||
      !accuracy.isFinite ||
      accuracy < 0 ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude.abs() > 90 ||
      longitude.abs() > 180 ||
      ((latitude * 1e8).round() == 0 && (longitude * 1e8).round() == 0)) {
    return false;
  }
  // Match the server's live window. A delivery requires a recent local fix.
  final limit = delivery
      ? const Duration(seconds: 30)
      : const Duration(minutes: 10);
  final age = now.difference(sampledAt);
  return age >= const Duration(seconds: -30) && age <= limit;
}
