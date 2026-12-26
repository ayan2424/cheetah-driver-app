import 'dart:async';

// Pure retry-scheduling logic for the offline queue (Astra H11).
//
// A queued POD/pick that fails with backoff stores `next_retry_at`,
// but nothing woke the app up when that time arrived: with stable
// connectivity the item sat queued until an unrelated trigger
// (connectivity change, login, manual retry) happened to fire.
// [OfflineSyncService] now arms a timer for the earliest due item
// using these helpers, and re-checks on resume/poll as a safety net.

/// Earliest future `next_retry_at` among [payloads], or null when no
/// item is waiting out a backoff. Items parked in the `failed` state
/// never auto-retry, and past-due items are due *now* (the caller's
/// sync pass handles them), so neither produces a wake-up time —
/// scheduling a past time would spin a timer/sync loop for items the
/// sync pass deliberately skips (another rider's queue, no session).
DateTime? earliestFutureRetryAt(
  Iterable<Map<dynamic, dynamic>> payloads, {
  required DateTime now,
}) {
  DateTime? earliest;
  for (final payload in payloads) {
    if (payload['sync_state'] == 'failed') continue;
    final retryAt = DateTime.tryParse(
      payload['next_retry_at']?.toString() ?? '',
    );
    if (retryAt == null || !retryAt.isAfter(now)) continue;
    if (earliest == null || retryAt.isBefore(earliest)) {
      earliest = retryAt;
    }
  }
  return earliest;
}

/// How long to arm the wake-up timer for, or null when no wake-up is
/// needed. Capped at [maxDelay] so a corrupt far-future timestamp
/// cannot park the timer for years; when the capped timer fires the
/// caller re-evaluates and re-arms if still needed.
Duration? retryWakeUpDelay(
  Iterable<Map<dynamic, dynamic>> payloads, {
  required DateTime now,
  Duration maxDelay = const Duration(hours: 4),
}) {
  final earliest = earliestFutureRetryAt(payloads, now: now);
  if (earliest == null) return null;
  final delay = earliest.difference(now);
  if (delay <= Duration.zero) return null;
  return delay > maxDelay ? maxDelay : delay;
}

/// Keeps a single alarm even when several uploads fail in one pass.
class RetryAlarm {
  Timer? _timer;

  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void schedule(
    Iterable<Map<dynamic, dynamic>> items,
    Future<void> Function() sync, {
    required DateTime now,
  }) {
    cancel();
    final delay = retryWakeUpDelay(items, now: now);
    if (delay == null) return;
    _timer = Timer(delay, () {
      _timer = null;
      unawaited(sync());
    });
  }
}
