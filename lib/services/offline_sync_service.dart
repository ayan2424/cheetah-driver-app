import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../controllers/parcel_controller.dart';
import '../controllers/wallet_controller.dart';
import 'api_service.dart';
import 'session_store.dart';

/// [OfflineSyncService] manages offline-first Proof of Delivery (POD) capture and synchronization.
///
/// Logistics Problem Solved:
/// Couriers frequently deliver packages in basements, rural zones, cargo containers, and elevators
/// where cellular reception drops completely. Without an offline queue, drivers would be blocked
/// from completing drop-offs, capturing recipient signatures, or obtaining delivery photos.
///
/// Architectural Design:
/// 1. Encrypted Local Storage (Hive + AES-256):
///    Payloads are stored in a dedicated Hive box (`offline_pod_queue`) encrypted using
///    [HiveAesCipher]. The 256-bit encryption key is generated via [Random.secure] and safely
///    stored in the device's hardware-backed Keystore (Android) or Keychain (iOS) via [FlutterSecureStorage].
/// 2. Zero-Token Payload Storage:
///    Payloads never store bearer authentication tokens directly. When connectivity returns,
///    the active, validated session token is dynamically loaded from [SessionStore] to avoid
///    token staleness or security exposure in local queue files.
/// 3. Reactive Auto-Sync:
///    Listens to [Connectivity().onConnectivityChanged]. The moment Wi-Fi or Mobile data is restored,
///    the service re-attempts transmission of all pending payloads sequentially.
/// 4. Idempotent Conflict-Safe Delivery:
///    A queued entry is only removed (`box.delete(key)`) once the Cheetah backend returns `success: true`.
///    If an upload fails (e.g. timeout or server error), the item remains securely queued for the next retry wave.
class OfflineSyncService {
  static const String boxName = 'offline_pod_queue';
  static const String _encryptionKeyName = 'offline_pod_queue_key_v1';
  static final FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  /// Global Hive box reference for queued offline deliveries.
  static late Box box;

  /// Connectivity listener subscription for auto-syncing when network returns.
  static StreamSubscription<List<ConnectivityResult>>? _subscription;

  /// Re-entrancy guard to prevent overlapping background sync executions.
  static bool _isSyncing = false;

  /// Initializes encrypted Hive storage and registers real-time network transition listeners.
  static Future<void> init() async {
    try {
      await _initEncrypted();
    } catch (_) {
      // Corrupt box / lost encryption key must not brick the app. Fall
      // back to a fresh box so new PODs can queue and sync; previously
      // encrypted items stay on disk untouched for support recovery.
      final dir = await getApplicationDocumentsDirectory();
      await Hive.initFlutter(dir.path);
      box = await Hive.openBox('${boxName}_fallback');
      _subscription = Connectivity().onConnectivityChanged.listen((
        List<ConnectivityResult> results,
      ) {
        if (results.any((r) => r != ConnectivityResult.none)) {
          syncPendingPods();
        }
      });
    }
  }

  static Future<void> _initEncrypted() async {
    final dir = await getApplicationDocumentsDirectory();
    await Hive.initFlutter(dir.path);

    // Read or generate hardware-backed AES-256 encryption key.
    final storedKey = await _secureStorage.read(key: _encryptionKeyName);
    if (storedKey != null && storedKey.isNotEmpty) {
      box = await Hive.openBox(
        boxName,
        encryptionCipher: HiveAesCipher(base64Url.decode(storedKey)),
      );
    } else if (await Hive.boxExists(boxName)) {
      // One-time migration for legacy unencrypted queues: read existing, encrypt, and rewrite.
      final legacyBox = await Hive.openBox(boxName);
      final pending = legacyBox.values
          .whereType<Map>()
          .map((value) => Map<dynamic, dynamic>.from(value))
          .toList();
      await legacyBox.close();
      await Hive.deleteBoxFromDisk(boxName);
      final key = await _loadOrCreateEncryptionKey();
      box = await Hive.openBox(boxName, encryptionCipher: HiveAesCipher(key));
      if (pending.isNotEmpty) {
        await box.addAll(pending);
      }
    } else {
      final key = await _loadOrCreateEncryptionKey();
      box = await Hive.openBox(boxName, encryptionCipher: HiveAesCipher(key));
    }

    // Automatically trigger queue sync whenever device regains internet connection.
    _subscription = Connectivity().onConnectivityChanged.listen((
      List<ConnectivityResult> results,
    ) {
      if (results.any((r) => r != ConnectivityResult.none)) {
        syncPendingPods();
      }
    });

    // A previously queued POD must also sync when the app starts online; a
    // connectivity-change event is not guaranteed in that scenario.
    unawaited(syncPendingPods());
  }

  /// Cancels connectivity stream listeners and releases resources on app shutdown.
  static void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }

  /// Generates a cryptographically strong 32-byte (256-bit) random key and stores it in secure storage.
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

  /// Persists a failed or offline Proof of Delivery submission to the encrypted local queue.
  ///
  /// Stored Fields:
  /// - `parcelId`: Internal shipment identifier.
  /// - `trackingNumber`: Human-readable AWB code.
  /// - `status`: Target state transition (e.g. 'Delivered').
  /// - `receiverName`: Recipient name who signed for package.
  /// - `description`: Courier field remarks / exception details.
  /// - `deliveryOtp`: Customer OTP verification code (if required).
  /// - `photo_path`: Local disk absolute path to captured evidence photo.
  /// - `signature_base64`: Base64 encoded PNG raster of recipient's vector signature.
  static Future<void> savePodToQueue(Map<String, dynamic> payload) async {
    final stored = Map<String, dynamic>.from(payload);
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
    // Dedupe: same rider + parcel + status already queued (double-tap,
    // retry after lost response) must not create a second entry that
    // later fails transition checks and sticks in the banner.
    for (final existing in box.values.whereType<Map>()) {
      if (existing['trackingNumber'] == stored['trackingNumber'] &&
          existing['status'] == stored['status'] &&
          (existing['owner_email'] ?? '') == (stored['owner_email'] ?? '')) {
        return;
      }
    }
    await box.add(stored);
  }

  /// Number of deliveries currently waiting for network connectivity to sync.
  static int get pendingCount => box.length;

  /// Iterates through pending offline deliveries and submits them to the live backend.
  ///
  /// Conflict & Retry Management:
  /// - Reads active session token from [SessionStore] on every run.
  /// - If the app is unauthenticated (e.g. driver logged out), sync pauses until next login.
  /// - Uploads multipart payload including local photo and signature image files.
  /// - Deletes from local Hive queue only when server acknowledges with `{success: true}`.
  /// - Retains entry in queue if network fails midway, preventing data loss.
  static Future<void> syncPendingPods() async {
    if (_isSyncing) return;
    if (box.isEmpty) return;

    final token = await SessionStore.readToken();
    if (token.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final currentOwner = (prefs.getString('user_email') ?? '')
        .trim()
        .toLowerCase();

    _isSyncing = true;
    bool anySynced = false;
    try {
    final keys = box.keys.toList();

    for (var key in keys) {
      final rawPayload = box.get(key);
      final payload = rawPayload is Map
          ? Map<dynamic, dynamic>.from(rawPayload)
          : null;
      if (payload != null) {
        // Cross-driver guard: queued evidence belongs to the rider who
        // captured it. If a different rider is signed in on this phone,
        // leave the item queued for its owner — never submit COD cash
        // or commission under the wrong account. Legacy items without
        // an owner (queued before this guard existed) still sync.
        final owner = (payload['owner_email'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        if (owner.isNotEmpty && owner != currentOwner) {
          continue;
        }
        try {
          File? photoFile;
          Uint8List? signatureBytes;

          if (payload['photo_path'] != null) {
            final file = File(payload['photo_path'].toString());
            if (await file.exists()) {
              photoFile = file;
            }
          }
          if (payload['status'] == 'Delivered' && photoFile == null) {
            // Never send a Delivered POD without its photo evidence;
            // keep it queued and visible for manual review instead.
            final updatedPayload = Map<String, dynamic>.from(payload);
            updatedPayload['sync_attempts'] =
                ((payload['sync_attempts'] as num?)?.toInt() ?? 0) + 1;
            updatedPayload['last_sync_error'] =
                'Delivery photo is missing on this device. '
                'Please contact dispatch before discarding.';
            updatedPayload['last_sync_attempt_at'] = DateTime.now()
                .toUtc()
                .toIso8601String();
            await box.put(key, updatedPayload);
            continue;
          }
          if (payload['signature_base64'] != null) {
            try {
              signatureBytes = base64Decode(
                payload['signature_base64'].toString(),
              );
            } catch (_) {
              final updatedPayload = Map<String, dynamic>.from(payload);
              updatedPayload['sync_attempts'] =
                  ((payload['sync_attempts'] as num?)?.toInt() ?? 0) + 1;
              updatedPayload['last_sync_error'] =
                  'Stored signature is corrupted on this device. '
                  'Please contact dispatch before discarding.';
              updatedPayload['last_sync_attempt_at'] = DateTime.now()
                  .toUtc()
                  .toIso8601String();
              await box.put(key, updatedPayload);
              continue;
            }
          }

          final res = await ApiService.updateStatusWithPod(
            token: token,
            parcelId: payload['parcelId'],
            trackingNumber: payload['trackingNumber'],
            status: payload['status'],
            receiverName: payload['receiverName'],
            description: payload['description'],
            deliveryOtp: payload['deliveryOtp'],
            photoFile: photoFile,
            signatureBytes: signatureBytes,
            deliveryLatitude: _readDouble(payload['delivery_latitude']),
            deliveryLongitude: _readDouble(payload['delivery_longitude']),
            cashCollected: _readDouble(payload['cash_collected']),
            clientRequestId: payload['client_request_id']?.toString(),
          );

          // Retain every rejected record for review/retry. An expired session,
          // reassigned run-sheet, or delayed server response must never erase
          // legal delivery evidence from the courier's device.
          if (res['success'] == true) {
            await box.delete(key);
            if (payload['photo_copied'] == true && photoFile != null) {
              try {
                await photoFile.delete();
              } catch (_) {}
            }
            anySynced = true;
          } else {
            final updatedPayload = Map<String, dynamic>.from(payload);
            updatedPayload['sync_attempts'] =
                ((payload['sync_attempts'] as num?)?.toInt() ?? 0) + 1;
            updatedPayload['last_sync_error'] =
                (res['error'] ?? 'The server rejected this delivery evidence.')
                    .toString();
            updatedPayload['last_sync_attempt_at'] = DateTime.now()
                .toUtc()
                .toIso8601String();
            await box.put(key, updatedPayload);
          }
        } catch (_) {
          // Leave item in the queue for next synchronization cycle
        }
      }
    }
    } finally {
      _isSyncing = false;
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

  static double? _readDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}
