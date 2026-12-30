import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../controllers/parcel_controller.dart';
import '../controllers/picking_controller.dart';
import '../utils/offline_retry.dart';
import '../utils/delivery_notice.dart';
import '../utils/queue_recovery.dart';
import '../utils/pick_item_logic.dart';
import '../controllers/wallet_controller.dart';
import 'api_service.dart';
import 'session_store.dart';

/// One queued POD as exposed to the UI (offline banner).
///
/// [key] identifies the entry for [OfflineSyncService.discardItem]:
/// a Hive key for encrypted-box entries, or `memory:<id>` for entries
/// held in memory only because secure storage was unavailable.
class QueuedPodItem {
  const QueuedPodItem({
    required this.key,
    required this.payload,
    required this.inMemoryOnly,
  });

  final dynamic key;
  final Map<dynamic, dynamic> payload;
  final bool inMemoryOnly;

  String get ownerEmail =>
      (payload['owner_email'] ?? '').toString().trim().toLowerCase();
  int get syncAttempts => (payload['sync_attempts'] as num?)?.toInt() ?? 0;
  String? get lastSyncError => payload['last_sync_error']?.toString();

  /// Queue entry kind: 'pick_item' for an offline warehouse pick,
  /// anything else (including legacy entries with no type) is a POD.
  String get type => (payload['type'] ?? 'pod').toString();
  bool get isPickItem => isQueuedPick(payload);

  /// True once the item exhausted its automatic retries (or is corrupt)
  /// and is waiting for the rider/dispatch to act. It is never deleted
  /// automatically.
  bool get isFailed => payload['sync_state'] == 'failed';
}

/// [OfflineSyncService] manages offline-first Proof of Delivery (POD)
/// capture and warehouse item picks, and their synchronization.
/// Both kinds share the one encrypted queue, told apart by the
/// payload `type` field ('pick_item'; legacy POD entries have none).
///
/// Security rules (audit C-1/C-5/C-8, M-3/M-5):
/// 1. Queued payloads (OTP, signature, GPS, receiver, cash) are ONLY
///    ever written to the AES-256 encrypted Hive box. There is no
///    plaintext fallback box: if the encrypted box cannot be opened,
///    new items are held in memory only, the rider is told clearly,
///    and nothing sensitive touches disk unencrypted. A plaintext
///    fallback box left by an older app version is migrated into the
///    encrypted box on startup and then deleted from disk.
/// 2. The sync re-entrancy guard is taken synchronously before any
///    `await`, so connectivity + login + manual sync can never upload
///    the same item twice at once.
/// 3. If queue init fails entirely, [box] is null and every public API
///    degrades to an empty/memory queue instead of throwing a
///    LateInitializationError into the home screen.
/// 4. Retries use per-item exponential backoff with a maximum attempt
///    count. After that the item stays queued in a visible `failed`
///    state — never silently dropped, never retried in a hot loop.
///    Corrupt items get a written error instead of sticking silently.
/// 5. The sync token/owner come from the live in-memory session when
///    secure storage failed at login (memory-only session), falling
///    back to [SessionStore]/prefs otherwise.
class OfflineSyncService {
  static const String boxName = 'offline_pod_queue';
  static const String _legacyFallbackBoxName = '${boxName}_fallback';
  static const String _encryptionKeyName = 'offline_pod_queue_key_v1';
  static final FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  /// Automatic attempts before an item parks in the `failed` state.
  static const int maxSyncAttempts = 8;

  /// Delay before retry number N (index = attempts already made - 1).
  /// Early retries stay inside the customer OTP validity window;
  /// later ones back off to protect battery/data on flaky networks.
  static const List<Duration> _backoffSchedule = [
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(hours: 2),
    Duration(hours: 4),
  ];

  /// The encrypted queue box, or null when it could not be opened.
  /// UI must use [queuedItems]/[queueChanges] instead of assuming a
  /// box exists (audit C-8).
  static Box? _box;
  static Box? get box => _box;

  static bool get isQueueAvailable => _box != null;

  /// Human-readable reason the encrypted queue is unavailable, for the
  /// offline banner. Null when the queue is healthy.
  static String? _queueUnavailableReason;
  static String? get queueUnavailableReason => _queueUnavailableReason;

  /// Bumped on every queue change (save/sync/discard/init), including
  /// memory-only entries that have no Hive box to listen to. The home
  /// banner should listen to this instead of `box.listenable()`.
  static final ValueNotifier<int> queueChanges = ValueNotifier<int>(0);
  static void _notifyQueueChanged() => queueChanges.value++;

  /// Live session provider registered by AuthController so a
  /// memory-only session (secure storage failed at login) can still
  /// sync its queued PODs (audit M-3). Returns token + owner email.
  static ({String token, String email}) Function()? sessionProvider;

  /// Items held in memory because the encrypted box is unavailable.
  /// They sync normally while the app lives; they are never written
  /// to disk in plaintext.
  static final List<Map<String, dynamic>> _memoryQueue = [];
  static int _nextMemoryId = 1;

  static StreamSubscription<List<ConnectivityResult>>? _subscription;

  /// Wake-up timer for the earliest item waiting out its backoff
  /// (Astra H11). Without it a transient server failure with stable
  /// connectivity stayed queued until an unrelated trigger fired,
  /// despite the "will retry automatically" message.
  static final _retryTimer = RetryAlarm();
  static bool _isSyncing = false;
  static bool _syncRequestedWhileSyncing = false;
  static Future<void>? _initFuture;
  static Future<void>? _recovery;

  /// Initializes encrypted Hive storage and the connectivity listener.
  /// Never throws: on failure the queue runs memory-only and
  /// [queueUnavailableReason] explains why.
  static Future<void> init() {
    return _initFuture ??= _init();
  }

  static Future<void> _init() async {
    try {
      await _initEncrypted();
      _queueUnavailableReason = null;
      // One-time rescue: an older app version may have left queued
      // PODs in a PLAINTEXT fallback box. Move them into the
      // encrypted box and delete the plaintext box from disk.
      await _migrateLegacyFallbackBox();
    } catch (_) {
      _box = null;
      _queueUnavailableReason =
          'Secure offline storage is unavailable on this device. '
          'Work captured offline is kept in app memory only — '
          'sync them before closing the app and contact dispatch.';
    }
    _subscription ??= Connectivity().onConnectivityChanged.listen((
      List<ConnectivityResult> results,
    ) {
      if (results.any((r) => r != ConnectivityResult.none)) {
        syncPendingPods();
      }
    });
    _notifyQueueChanged();
    // A previously queued POD must also sync when the app starts
    // online; a connectivity-change event is not guaranteed then.
    unawaited(syncPendingPods());
  }

  static Future<void> _initEncrypted() async {
    final dir = await getApplicationDocumentsDirectory();
    await Hive.initFlutter(dir.path);

    final storedKey = await _secureStorage.read(key: _encryptionKeyName);
    if (storedKey != null && storedKey.isNotEmpty) {
      _box = await Hive.openBox(
        boxName,
        encryptionCipher: HiveAesCipher(base64Url.decode(storedKey)),
      );
    } else if (await Hive.boxExists(boxName)) {
      // One-time migration for legacy unencrypted queues: read
      // existing items, then rewrite them into an encrypted box and
      // delete the plaintext box.
      final legacyBox = await Hive.openBox(boxName);
      final pending = legacyBox.values
          .whereType<Map>()
          .map((value) => Map<dynamic, dynamic>.from(value))
          .toList();
      await legacyBox.close();
      await Hive.deleteBoxFromDisk(boxName);
      final key = await _loadOrCreateEncryptionKey();
      _box = await Hive.openBox(boxName, encryptionCipher: HiveAesCipher(key));
      if (pending.isNotEmpty) {
        await _box!.addAll(pending);
      }
    } else {
      final key = await _loadOrCreateEncryptionKey();
      _box = await Hive.openBox(boxName, encryptionCipher: HiveAesCipher(key));
    }
  }

  /// Moves any items stranded in the old plaintext fallback box into
  /// the encrypted box, then deletes the plaintext box. Best-effort:
  /// if migration fails the fallback box is left untouched for the
  /// next launch (dedupe below prevents double-import).
  static Future<void> _migrateLegacyFallbackBox() async {
    final box = _box;
    if (box == null) return;
    try {
      if (!await Hive.boxExists(_legacyFallbackBoxName)) return;
      final fallback = await Hive.openBox(_legacyFallbackBoxName);
      final stranded = fallback.values
          .whereType<Map>()
          .map((value) => Map<dynamic, dynamic>.from(value))
          .toList();
      await fallback.close();
      for (final item in stranded) {
        if (!_isDuplicate(item, durableOnly: true)) {
          await box.add(item);
        }
      }
      await Hive.deleteBoxFromDisk(_legacyFallbackBoxName);
      if (stranded.isNotEmpty) _notifyQueueChanged();
    } catch (_) {
      // Leave the fallback box for a later launch; never block startup
      // or lose the stranded items by deleting before a safe copy.
    }
  }

  static bool _isDuplicate(
    Map<dynamic, dynamic> candidate, {
    bool durableOnly = false,
  }) {
    bool sameItem(Map<dynamic, dynamic> existing) {
      if (isQueuedPick(candidate)) {
        // One queued pick per task item per picker: a double-tap or a
        // retry after a lost response must not queue the pick twice.
        if (!isQueuedPick(existing)) return false;
        final eventId = candidate['client_event_id']?.toString();
        if (eventId != null &&
            eventId.isNotEmpty &&
            existing['client_event_id']?.toString() == eventId) {
          return true;
        }
        return existing['task_id'] == candidate['task_id'] &&
            existing['item_id'] == candidate['item_id'] &&
            (existing['owner_email'] ?? '') == (candidate['owner_email'] ?? '');
      }
      if (isQueuedPick(existing)) return false;
      final candidateId = candidate['client_request_id']?.toString();
      if (candidateId != null && candidateId.isNotEmpty) {
        return existing['client_request_id']?.toString() == candidateId;
      }
      return existing['trackingNumber'] == candidate['trackingNumber'] &&
          existing['status'] == candidate['status'] &&
          (existing['owner_email'] ?? '') == (candidate['owner_email'] ?? '');
    }

    final box = _box;
    if (box != null &&
        box.values.whereType<Map>().any(
          (e) => sameItem(Map<dynamic, dynamic>.from(e)),
        )) {
      return true;
    }
    return !durableOnly && _memoryQueue.any(sameItem);
  }

  /// Cancels connectivity stream listeners on app shutdown.
  static void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _retryTimer.cancel();
  }

  /// Arms (or clears) the wake-up timer for the earliest queued
  /// item still in backoff. Called after every queue change and
  /// every sync pass, so the schedule always matches the queue.
  /// When the timer fires it simply runs the normal sync pass,
  /// which re-arms for the next due item.
  static void _scheduleRetryTimer() {
    _retryTimer.schedule(
      queuedItems().map((item) => item.payload),
      syncPendingPods,
      now: DateTime.now().toUtc(),
    );
  }

  static Future<List<int>> _loadOrCreateEncryptionKey() async {
    final stored = await _secureStorage.read(key: _encryptionKeyName);
    if (stored != null && stored.isNotEmpty) {
      return base64Url.decode(stored);
    }
    final key = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    await _secureStorage.write(
      key: _encryptionKeyName,
      value: base64Url.encode(key),
    );
    return key;
  }

  /// All queued items (encrypted box + memory-only), optionally
  /// filtered to one rider. Returns an empty list when the queue is
  /// unavailable — never throws (audit C-8). The banner must pass the
  /// signed-in rider's email so another rider's items/errors are
  /// never shown or discarded (audit C-2).
  static List<QueuedPodItem> queuedItems({String? ownerEmail, String? type}) {
    final items = <QueuedPodItem>[];
    final box = _box;
    if (box != null) {
      for (final key in box.keys) {
        final raw = box.get(key);
        if (raw is Map) {
          items.add(
            QueuedPodItem(
              key: key,
              payload: Map<dynamic, dynamic>.from(raw),
              inMemoryOnly: false,
            ),
          );
        }
      }
    }
    for (final payload in _memoryQueue) {
      items.add(
        QueuedPodItem(
          key: 'memory:${payload['_memory_id']}',
          payload: Map<dynamic, dynamic>.from(payload),
          inMemoryOnly: true,
        ),
      );
    }
    var result = items;
    if (type != null) {
      result = result.where((i) => i.type == type).toList();
    }
    if (ownerEmail == null) return result;
    // Ownership rule (audit C-2 + item picking): another account's
    // entries are never shown; an ownerless pick is corrupt and is
    // shown to nobody, while legacy ownerless PODs keep working.
    return result
        .where((i) => queuedEntryBelongsTo(i.payload, ownerEmail))
        .toList();
  }

  /// Number of deliveries waiting to sync. Safe when init failed.
  static int get pendingCount => (_box?.length ?? 0) + _memoryQueue.length;

  /// Persists an offline POD to the encrypted queue. If the encrypted
  /// box is unavailable the item is held in memory only and the rider
  /// is warned — it is NEVER written to a plaintext box (audit C-1).
  static Future<void> savePodToQueue(Map<String, dynamic> payload) =>
      _saveToQueue(payload);

  /// Persists an offline item pick to the same encrypted queue
  /// (payload `type: pick_item`, with the picker's `owner_email` and
  /// a unique `client_event_id`). Same rules as PODs: encrypted box
  /// or memory only, never plaintext (audit C-1).
  static Future<void> savePickToQueue(Map<String, dynamic> payload) =>
      _saveToQueue(payload);

  static Future<void> _saveToQueue(Map<String, dynamic> payload) async {
    await init();
    if (_box == null) {
      // Secure storage may have recovered since startup: retry the
      // encrypted box once per save instead of staying memory-only
      // for the whole session, and move any memory-held items in.
      _initFuture = null;
      await init();
    }
    final stored = Map<String, dynamic>.from(payload);
    if (_isDuplicate(stored)) return;
    stored['sync_state'] = 'pending';
    stored['sync_attempts'] = 0;
    // The image picker hands back a cache/temp file that the OS may
    // delete before sync. Copy POD photos into app documents so the
    // evidence survives until the server accepts it.
    final photoPath = stored['photo_path']?.toString();
    if (photoPath != null && photoPath.isNotEmpty) {
      try {
        final source = File(photoPath);
        if (await source.exists()) {
          final docs = await getApplicationDocumentsDirectory();
          final dir = Directory('${docs.path}/pod_queue_photos');
          await dir.create(recursive: true);
          final ext = photoPath.contains('.')
              ? photoPath.split('.').last
              : 'jpg';
          final dest = File(
            '${dir.path}/pod_${DateTime.now().microsecondsSinceEpoch}.$ext',
          );
          await source.copy(dest.path);
          stored['photo_path'] = dest.path;
          stored['photo_copied'] = true;
        }
      } catch (_) {
        // Keep the original path; sync will refuse to send a Delivered
        // POD without its photo rather than silently dropping evidence.
      }
    }
    final box = _box;
    if (box != null) {
      try {
        await box.add(stored);
        _notifyQueueChanged();
        _scheduleRetryTimer();
        return;
      } catch (_) {
        // Disk/box failure mid-save: fall through to memory-only
        // rather than plaintext or losing the evidence silently.
      }
    }
    stored['_memory_id'] = _nextMemoryId++;
    _memoryQueue.add(stored);
    _scheduleRetryTimer();
    _queueUnavailableReason ??=
        'Secure offline storage is unavailable on this device. '
        'Work captured offline is kept in app memory only — '
        'sync them before closing the app and contact dispatch.';
    _notifyQueueChanged();
    Get.snackbar(
      'Secure storage unavailable',
      isQueuedPick(stored)
          ? 'This pick is kept in app memory only and will be lost if '
                'the app closes before it syncs. Please reconnect and '
                'sync now, or contact dispatch.'
          : 'This delivery is kept in app memory only and will be lost if '
                'the app closes before it syncs. Please reconnect and sync '
                'now, or contact dispatch.',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 8),
    );
  }

  /// Discards one queued item by [QueuedPodItem.key]. Refuses to
  /// discard another rider's evidence (audit C-2): the item's owner
  /// must match the signed-in rider (legacy ownerless items excepted).
  /// Returns true when an item was removed.
  static Future<bool> discardItem(dynamic key) async {
    final session = await _resolveSession();
    await _recovery;
    bool ownerAllowed(Map<dynamic, dynamic> payload) =>
        queuedEntryBelongsTo(payload, session.email);

    if (key is String && key.startsWith('memory:')) {
      final id = int.tryParse(key.substring('memory:'.length));
      final index = _memoryQueue.indexWhere((p) => p['_memory_id'] == id);
      if (index < 0 || !ownerAllowed(_memoryQueue[index])) return false;
      final removed = _memoryQueue.removeAt(index);
      await _deleteCopiedPhoto(removed);
      _notifyQueueChanged();
      _scheduleRetryTimer();
      return true;
    }
    final box = _box;
    if (box == null) return false;
    final raw = box.get(key);
    if (raw is! Map) return false;
    final payload = Map<dynamic, dynamic>.from(raw);
    if (!ownerAllowed(payload)) return false;
    await box.delete(key);
    await _deleteCopiedPhoto(payload);
    _notifyQueueChanged();
    _scheduleRetryTimer();
    return true;
  }

  static Future<void> _deleteCopiedPhoto(Map<dynamic, dynamic> payload) async {
    if (payload['photo_copied'] != true) return;
    final path = payload['photo_path']?.toString();
    if (path == null || path.isEmpty) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// Manual retry from the banner: clears the failed state/backoff of
  /// the signed-in rider's items and syncs immediately.
  static Future<void> retryFailedItems() async {
    final session = await _resolveSession();
    await _recovery;
    for (final item in queuedItems(ownerEmail: session.email)) {
      if (!item.isFailed && item.payload['next_retry_at'] == null) {
        continue;
      }
      final updated = Map<String, dynamic>.from(item.payload);
      updated['sync_state'] = 'pending';
      updated['sync_attempts'] = 0;
      updated.remove('next_retry_at');
      await _persist(item.key, updated);
    }
    _notifyQueueChanged();
    await syncPendingPods();
  }

  static Future<void> _persist(
    dynamic key,
    Map<String, dynamic> payload,
  ) async {
    if (key is String && key.startsWith('memory:')) {
      final id = int.tryParse(key.substring('memory:'.length));
      final index = _memoryQueue.indexWhere((p) => p['_memory_id'] == id);
      if (index >= 0) _memoryQueue[index] = payload;
      return;
    }
    await _box?.put(key, payload);
  }

  static Future<void> _remove(dynamic key) async {
    if (key is String && key.startsWith('memory:')) {
      final id = int.tryParse(key.substring('memory:'.length));
      _memoryQueue.removeWhere((p) => p['_memory_id'] == id);
      return;
    }
    await _box?.delete(key);
  }

  /// Token + owner from the live session first (memory-only sessions
  /// included), then secure storage / prefs (audit M-3).
  static Future<({String token, String email})> _resolveSession() async {
    var token = '';
    var email = '';
    final live = sessionProvider?.call();
    if (live != null) {
      token = live.token;
      email = live.email.trim().toLowerCase();
    }
    if (token.isEmpty) {
      token = await SessionStore.readToken();
    }
    if (email.isEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        email = (prefs.getString('user_email') ?? '').trim().toLowerCase();
      } catch (_) {}
    }
    return (token: token, email: email);
  }

  /// Uploads queued PODs sequentially. The guard is taken
  /// synchronously before any await (audit C-5); a sync requested
  /// while one is running is replayed once afterwards instead of
  /// running concurrently. Items in backoff or the `failed` state
  /// are skipped — use [retryFailedItems] for a manual retry.
  static Future<void> syncPendingPods() async {
    if (_isSyncing) {
      _syncRequestedWhileSyncing = true;
      return;
    }
    _isSyncing = true;
    try {
      do {
        _syncRequestedWhileSyncing = false;
        await _syncOnce();
      } while (_syncRequestedWhileSyncing);
    } finally {
      _isSyncing = false;
      // Whatever is still queued after this pass (backoff, another
      // rider's item, no session yet) gets its wake-up re-armed
      // from the fresh next_retry_at values (H11).
      _scheduleRetryTimer();
    }
  }

  static Future<void> _syncOnce() async {
    if (pendingCount == 0) return;
    final box = _box;
    if (box != null && _memoryQueue.isNotEmpty) {
      // Move records before taking the upload snapshot. A memory-only
      // queue entry must never match itself during duplicate detection.
      _recovery = recoverMemoryQueue(
        _memoryQueue,
        alreadyStored: (entry) => _isDuplicate(entry, durableOnly: true),
        write: (entry) async {
          await box.add(entry);
        },
      );
      try {
        await _recovery;
      } finally {
        _recovery = null;
        _queueUnavailableReason = _memoryQueue.isEmpty
            ? null
            : 'Some evidence is in memory only. Sync before closing the app.';
        _notifyQueueChanged();
      }
    }
    final session = await _resolveSession();
    if (session.token.isEmpty) return;

    var anySynced = false;
    var anyPickSynced = false;
    var changed = false;
    for (final item in queuedItems()) {
      final payload = item.payload;
      // Cross-account guard: a queued POD/pick belongs to the rider
      // or picker who captured it. Leave another account's item
      // queued for its owner; never sync it under this session.
      if (!queuedEntryBelongsTo(payload, session.email)) {
        continue;
      }
      if (item.isFailed) continue;
      final nextRetry = DateTime.tryParse(
        payload['next_retry_at']?.toString() ?? '',
      );
      if (nextRetry != null && nextRetry.isAfter(DateTime.now().toUtc())) {
        continue;
      }

      final outcome = await _attemptUpload(item, session.token);
      changed = true;
      if (outcome == _UploadOutcome.codeUnconfirmed && Get.overlayContext != null) {
        // The server committed this change. A UI notification cannot requeue it.
        final tracking = payload['trackingNumber'];
        Get.snackbar('Check delivery code · $tracking', deliveryCodeWarning);
      }
      if (outcome != _UploadOutcome.failed) {
        anySynced = true;
        if (item.isPickItem) anyPickSynced = true;
      }
    }
    if (changed) _notifyQueueChanged();
    if (anyPickSynced && Get.isRegistered<PickingController>()) {
      // Server now has the queued picks: refresh tasks/progress so
      // the picker sees confirmed state instead of "sync pending".
      unawaited(Get.find<PickingController>().fetchTasks());
    }
    if (anySynced) {
      if (Get.isRegistered<ParcelController>()) {
        unawaited(Get.find<ParcelController>().fetchParcels());
      }
      if (Get.isRegistered<WalletController>()) {
        unawaited(Get.find<WalletController>().fetchWallet());
      }
    }
  }

  static Future<_UploadOutcome> _attemptUpload(
    QueuedPodItem item,
    String token,
  ) async {
    if (item.isPickItem) return _attemptPickUpload(item, token);
    final payload = item.payload;
    try {
      // Coerce/validate required fields: a corrupt item (wrong types
      // from an old version or damaged storage) must surface a clear
      // error and park in `failed`, not throw silently forever
      // (audit M-5).
      final parcelId = _requiredString(payload['parcelId']);
      final trackingNumber = _requiredString(payload['trackingNumber']);
      final status = _requiredString(payload['status']);
      if (parcelId == null || trackingNumber == null || status == null) {
        await _recordFailure(
          item,
          'This queued delivery is corrupted on the device and cannot '
          'be sent. Please contact dispatch before discarding.',
          permanent: true,
        );
        return _UploadOutcome.failed;
      }

      File? photoFile;
      final photoPath = payload['photo_path']?.toString();
      if (photoPath != null && photoPath.isNotEmpty) {
        final file = File(photoPath);
        if (await file.exists()) photoFile = file;
      }
      if (status == 'Delivered' && photoFile == null) {
        await _recordFailure(
          item,
          'Delivery photo is missing on this device. '
          'Please contact dispatch before discarding.',
        );
        return _UploadOutcome.failed;
      }

      Uint8List? signatureBytes;
      final signature = payload['signature_base64']?.toString();
      if (signature != null && signature.isNotEmpty) {
        try {
          signatureBytes = base64Decode(signature);
        } catch (_) {
          await _recordFailure(
            item,
            'Stored signature is corrupted on this device. '
            'Please contact dispatch before discarding.',
          );
          return _UploadOutcome.failed;
        }
      }
      if (status == 'Delivered' &&
          (signatureBytes == null || signatureBytes.isEmpty)) {
        await _recordFailure(
          item,
          'Delivery signature is missing on this device. '
          'Please contact dispatch before discarding.',
        );
        return _UploadOutcome.failed;
      }

      final res = await ApiService.updateStatusWithPod(
        token: token,
        parcelId: parcelId,
        trackingNumber: trackingNumber,
        status: status,
        receiverName: payload['receiverName']?.toString() ?? '',
        description: payload['description']?.toString() ?? '',
        deliveryOtp: payload['deliveryOtp']?.toString(),
        photoFile: photoFile,
        signatureBytes: signatureBytes,
        deliveryLatitude: _readDouble(payload['delivery_latitude']),
        deliveryLongitude: _readDouble(payload['delivery_longitude']),
        cashCollected: _readDouble(payload['cash_collected']),
        expectedAtCapture: _readDouble(payload['expected_cash_at_capture']),
        clientRequestId: payload['client_request_id']?.toString(),
      );

      if (res['success'] == true) {
        await _remove(item.key);
        if (photoFile != null) {
          await _deleteCopiedPhoto(payload);
        }
        return deliveryCodeUnconfirmed(status, res)
            ? _UploadOutcome.codeUnconfirmed
            : _UploadOutcome.synced;
      }

      if (res['http_status'] == 401) {
        // Session died, not the evidence: keep the item ready for the
        // same rider's next login without burning retry attempts.
        final updated = Map<String, dynamic>.from(payload);
        updated['last_sync_error'] =
            'Session expired. Sign in again to sync this delivery.';
        updated['last_sync_attempt_at'] = DateTime.now()
            .toUtc()
            .toIso8601String();
        updated.remove('next_retry_at');
        await _persist(item.key, updated);
        return _UploadOutcome.failed;
      }

      await _recordFailure(
        item,
        (res['error'] ?? 'The server rejected this delivery evidence.')
            .toString(),
        permanent: res['cash_review_required'] == true,
      );
      return _UploadOutcome.failed;
    } catch (e) {
      // Never silent: record what happened so the banner/dispatch can
      // see why this item is stuck (audit M-5).
      await _recordFailure(
        item,
        'Sync failed on this device (${e.runtimeType}). '
        'It will retry automatically; contact dispatch if it '
        'keeps failing.',
      );
      return _UploadOutcome.failed;
    }
  }

  /// Uploads one queued item pick with its original
  /// `client_event_id`, so a retry after a lost response is
  /// idempotent on the server. A definitive server rejection
  /// (wrong scan, unresolved/invalid pick — any 4xx except
  /// 408/429) parks the entry in `failed` for the picker to see
  /// and discard/re-pick; it is never retried in a loop and never
  /// silently dropped.
  static Future<_UploadOutcome> _attemptPickUpload(
    QueuedPodItem item,
    String token,
  ) async {
    final payload = item.payload;
    try {
      final taskId = pickInt(payload['task_id']);
      final itemId = pickInt(payload['item_id']);
      final quantityToPick = pickInt(payload['quantity_to_pick']);
      final quantityPicked = pickInt(payload['quantity_picked']);
      final shortReason = payload['short_reason']?.toString();
      if (taskId <= 0 ||
          itemId <= 0 ||
          validatePick(
                quantityToPick: quantityToPick,
                quantityPicked: quantityPicked,
                shortReason: shortReason,
              ) !=
              null) {
        await _recordFailure(
          item,
          'This queued pick is corrupted on the device and cannot '
          'be sent. Please contact dispatch before discarding.',
          permanent: true,
        );
        return _UploadOutcome.failed;
      }

      final res = await ApiService.pickItem(
        token: token,
        taskId: taskId,
        itemId: itemId,
        quantityPicked: quantityPicked,
        shortReason: shortReason,
        scannedCode: payload['scanned_code']?.toString(),
        clientEventId: payload['client_event_id']?.toString(),
      );

      if (res['success'] == true) {
        await _remove(item.key);
        return _UploadOutcome.synced;
      }

      if (res['http_status'] == 401) {
        // Session died, not the pick: keep it ready for the same
        // picker's next login without burning retry attempts.
        final updated = Map<String, dynamic>.from(payload);
        updated['last_sync_error'] =
            'Session expired. Sign in again to sync this pick.';
        updated['last_sync_attempt_at'] = DateTime.now()
            .toUtc()
            .toIso8601String();
        updated.remove('next_retry_at');
        await _persist(item.key, updated);
        return _UploadOutcome.failed;
      }

      final httpStatus = pickInt(res['http_status']);
      final definitiveRejection =
          httpStatus >= 400 &&
          httpStatus < 500 &&
          httpStatus != 408 &&
          httpStatus != 429;
      await _recordFailure(
        item,
        (res['error'] ?? 'The server rejected this pick.').toString(),
        permanent: definitiveRejection,
      );
      return _UploadOutcome.failed;
    } catch (e) {
      await _recordFailure(
        item,
        'Pick sync failed on this device (${e.runtimeType}). '
        'It will retry automatically; contact dispatch if it '
        'keeps failing.',
      );
      return _UploadOutcome.failed;
    }
  }

  /// Counts the attempt, writes the error, and either schedules the
  /// next retry with backoff or parks the item in `failed` after
  /// [maxSyncAttempts] (or immediately when [permanent]).
  static Future<void> _recordFailure(
    QueuedPodItem item,
    String error, {
    bool permanent = false,
  }) async {
    final attempts = item.syncAttempts + 1;
    final updated = Map<String, dynamic>.from(item.payload);
    updated['sync_attempts'] = attempts;
    updated['last_sync_error'] = error;
    updated['last_sync_attempt_at'] = DateTime.now().toUtc().toIso8601String();
    if (permanent || attempts >= maxSyncAttempts) {
      updated['sync_state'] = 'failed';
      updated.remove('next_retry_at');
      if (!permanent) {
        updated['last_sync_error'] =
            '$error Automatic retries stopped after $attempts attempts — '
            'tap Retry or contact dispatch.';
      }
    } else {
      updated['sync_state'] = 'pending';
      final delay =
          _backoffSchedule[min(attempts - 1, _backoffSchedule.length - 1)];
      updated['next_retry_at'] = DateTime.now()
          .toUtc()
          .add(delay)
          .toIso8601String();
    }
    await _persist(item.key, updated);
    // Another upload in this pass can outlast the backoff. Arm immediately
    // so the busy guard requests a follow-up pass in that case.
    _scheduleRetryTimer();
  }

  static String? _requiredString(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static double? _readDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}

enum _UploadOutcome { synced, codeUnconfirmed, failed }
