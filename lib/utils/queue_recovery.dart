/// The caller serializes recovery with uploads. Only the encrypted store
/// can confirm that a memory item already has a durable copy.
Future<void> recoverMemoryQueue(
  List<Map<String, dynamic>> memory, {
  required bool Function(Map<String, dynamic>) alreadyStored,
  required Future<void> Function(Map<String, dynamic>) write,
}) async {
  for (final entry in memory.toList()) {
    final copy = Map<String, dynamic>.from(entry)..remove('_memory_id');
    try {
      if (!alreadyStored(copy)) await write(copy);
    } catch (_) {
      // A failed write leaves this and subsequent items available to sync.
      return;
    }
    memory.remove(entry);
  }
}
