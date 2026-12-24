import 'dart:math';

/// Pure, testable rules for item-level warehouse picking.
///
/// Kept free of Flutter/GetX/network so the scan-match, short-pick
/// reason, progress and offline-queue ownership rules can be unit
/// tested directly. The picking UI and controller must use these
/// helpers instead of re-implementing the rules inline.

/// Short-pick reasons accepted by `wms_pick_item.php`.
const List<String> pickShortReasons = [
  'item_missing',
  'damaged',
  'wrong_location',
  'insufficient_stock',
];

/// Simple picker-facing label (English source string for localize()).
String pickShortReasonLabel(String? reason) {
  switch (reason) {
    case 'item_missing':
      return 'Item missing';
    case 'damaged':
      return 'Item damaged';
    case 'wrong_location':
      return 'Wrong location';
    case 'insufficient_stock':
      return 'Not enough stock';
    default:
      return (reason ?? '').replaceAll('_', ' ');
  }
}

bool isValidShortReason(String? reason) =>
    reason != null && pickShortReasons.contains(reason);

/// An item needs no more work once the server (or a queued offline
/// pick) marked it Picked or Short Picked.
bool isResolvedPickStatus(dynamic status) {
  final value = (status ?? '').toString().trim().toLowerCase();
  return value == 'picked' || value == 'short picked';
}

int pickInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse((value ?? '').toString().trim()) ?? 0;
}

String _normalizeCode(dynamic value) =>
    (value ?? '').toString().trim().toLowerCase();

/// Every code that legitimately identifies this pick line: the
/// product barcode, the SKU, and the shelf/bin location barcodes.
/// Zone/aisle codes are deliberately excluded — they cover many
/// shelves, so matching them would not prove the picker is at the
/// right bin.
List<String> pickItemAcceptedCodes(Map<dynamic, dynamic> item) {
  const fields = [
    'product_barcode',
    'barcode',
    'sku',
    'shelf_barcode',
    'shelf_code',
    'bin_barcode',
    'bin_code',
  ];
  final codes = <String>[];
  for (final field in fields) {
    final code = _normalizeCode(item[field]);
    if (code.isNotEmpty && !codes.contains(code)) codes.add(code);
  }
  return codes;
}

/// True when [scannedCode] belongs to this item (product barcode,
/// SKU, shelf or bin code). Comparison ignores case and surrounding
/// whitespace, as scanners and printed labels differ in both.
bool scanMatchesPickItem(Map<dynamic, dynamic> item, String scannedCode) {
  final code = _normalizeCode(scannedCode);
  if (code.isEmpty) return false;
  return pickItemAcceptedCodes(item).contains(code);
}

/// Validates a pick before it is submitted or queued offline.
/// Returns an error code, or null when the pick may go ahead:
/// - `invalid_quantity`: picked qty outside 0..quantity_to_pick
/// - `short_reason_required`: short pick without a reason
/// - `short_reason_invalid`: reason the server does not accept
String? validatePick({
  required int quantityToPick,
  required int quantityPicked,
  String? shortReason,
}) {
  if (quantityToPick <= 0 ||
      quantityPicked < 0 ||
      quantityPicked > quantityToPick) {
    return 'invalid_quantity';
  }
  if (quantityPicked < quantityToPick) {
    if (shortReason == null || shortReason.isEmpty) {
      return 'short_reason_required';
    }
    if (!isValidShortReason(shortReason)) return 'short_reason_invalid';
  }
  return null;
}

/// Items of a task as maps (empty when the server sent none).
List<Map<String, dynamic>> pickTaskItems(Map<dynamic, dynamic> task) {
  final raw = task['items'];
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
}

/// Progress for one task card.
///
/// When the item list is present it is the local truth: an item
/// counts as resolved when the server resolved it OR a queued
/// offline pick for it is waiting to sync (so offline progress is
/// never lost from the picker's view). Without items, the server
/// `progress {total_items, resolved_items}` block is used.
({int total, int resolved, int remaining}) pickTaskProgress(
  Map<dynamic, dynamic> task, {
  Set<int> queuedItemIds = const {},
}) {
  final items = pickTaskItems(task);
  if (items.isNotEmpty) {
    var resolved = 0;
    for (final item in items) {
      if (isResolvedPickStatus(item['status']) ||
          queuedItemIds.contains(pickInt(item['id']))) {
        resolved++;
      }
    }
    final total = items.length;
    return (total: total, resolved: resolved, remaining: total - resolved);
  }
  final progress = task['progress'];
  var total = 0;
  var resolved = 0;
  if (progress is Map) {
    total = pickInt(progress['total_items']);
    resolved = pickInt(progress['resolved_items']);
  }
  if (resolved > total) resolved = total;
  if (resolved < 0) resolved = 0;
  return (total: total, resolved: resolved, remaining: total - resolved);
}

/// A task may be completed only when every item is resolved.
/// A task with no items/progress is never completable from the app.
bool canCompletePickTask(
  Map<dynamic, dynamic> task, {
  Set<int> queuedItemIds = const {},
}) {
  final progress = pickTaskProgress(task, queuedItemIds: queuedItemIds);
  return progress.total > 0 && progress.remaining == 0;
}

/// Returns a copy of [item] as it should look locally while its pick
/// is queued offline: resolved status/qty/reason plus a
/// `sync_pending` marker so the UI can show "sync baqi" instead of
/// pretending the server already confirmed it.
Map<String, dynamic> applyQueuedPickToItem(
  Map<dynamic, dynamic> item,
  Map<dynamic, dynamic> queuedPick,
) {
  final copy = Map<String, dynamic>.from(item);
  final quantityToPick = pickInt(
    queuedPick['quantity_to_pick'] ?? item['quantity_to_pick'],
  );
  final quantityPicked = pickInt(queuedPick['quantity_picked']);
  copy['quantity_picked'] = quantityPicked;
  copy['status'] = quantityPicked < quantityToPick ? 'Short Picked' : 'Picked';
  final reason = queuedPick['short_reason']?.toString();
  if (reason != null && reason.isNotEmpty) copy['short_reason'] = reason;
  copy['sync_pending'] = true;
  copy['sync_failed'] = queuedPick['sync_state'] == 'failed';
  return copy;
}

/// Builds the encrypted-queue payload for one offline pick.
/// [ownerEmail] ties the entry to the picker who captured it; it
/// must only ever sync (or be discarded) under that same account.
Map<String, dynamic> buildQueuedPickPayload({
  required String ownerEmail,
  required int taskId,
  required int itemId,
  required int quantityToPick,
  required int quantityPicked,
  String? shortReason,
  String? scannedCode,
  String? productName,
  required String clientEventId,
}) {
  return {
    'type': 'pick_item',
    'owner_email': ownerEmail.trim().toLowerCase(),
    'task_id': taskId,
    'item_id': itemId,
    'quantity_to_pick': quantityToPick,
    'quantity_picked': quantityPicked,
    'short_reason': quantityPicked < quantityToPick ? shortReason : null,
    'scanned_code': (scannedCode == null || scannedCode.isEmpty)
        ? null
        : scannedCode,
    'product_name': productName,
    'client_event_id': clientEventId,
    'queued_at': DateTime.now().toUtc().toIso8601String(),
  };
}

/// True when a queued entry is an item pick (legacy POD entries have
/// no `type` and are not picks).
bool isQueuedPick(Map<dynamic, dynamic> payload) =>
    payload['type'] == 'pick_item';

/// Ownership rule for the offline queue: an entry may sync or be
/// discarded only by the account that captured it. Legacy ownerless
/// POD entries keep their historical behaviour; a queued pick always
/// carries an owner, so an ownerless pick is treated as corrupt and
/// is never synced under whoever happens to be signed in.
bool queuedEntryBelongsTo(Map<dynamic, dynamic> payload, String sessionEmail) {
  final owner = (payload['owner_email'] ?? '').toString().trim().toLowerCase();
  final session = sessionEmail.trim().toLowerCase();
  if (owner.isEmpty) return !isQueuedPick(payload);
  return session.isNotEmpty && owner == session;
}

/// Unique id for one pick event, sent as `client_event_id` so a
/// retry after a lost response cannot record the pick twice.
String newClientEventId() =>
    'pick-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
    '${Random.secure().nextInt(1 << 32).toRadixString(36)}';
