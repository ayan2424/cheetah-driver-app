import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../models/parcel_model.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/offline_sync_service.dart';
import 'auth_controller.dart';
import 'wallet_controller.dart';
import 'dart:convert';
import 'dart:math';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';

/// [ParcelController] manages the courier's assigned delivery manifest, multi-status filtering,
/// real-time search queries, summary statistics, and online/offline Proof of Delivery (POD) submissions.
///
/// Core Capabilities:
/// 1. Manifest Isolation & Sync: Fetches parcels assigned strictly to the authenticated driver.
/// 2. Instant Substring Search: Evaluates tracking numbers, recipient names, addresses, and phone numbers in-memory.
/// 3. Resilient POD Flow: Seamlessly catches offline network states and redirects delivery submissions
///    to the encrypted [OfflineSyncService] queue without interrupting courier workflow.
/// 4. Post-Delivery Ledger Reconciliation: Automatically refreshes parcel lists and COD totals upon successful POD.
class ParcelController extends GetxController {
  var isLoading = false.obs;
  var isSubmittingPod = false.obs;
  var parcelsList = <ParcelModel>[].obs;
  var filteredParcels = <ParcelModel>[].obs;
  var activeFilter = 'all'.obs;
  var totalAssigned = 0.obs;
  int _fetchSequence = 0;
  var searchQuery = ''.obs;

  final TextEditingController searchController = TextEditingController();

  var stats = ParcelStats(
    outForDelivery: 0,
    inTransit: 0,
    deliveredToday: 0,
    codTotal: 0.0,
  ).obs;

  final AuthController authController = Get.find();

  @override
  void onInit() {
    super.onInit();
    fetchParcels();
    // Auto-fetch whenever userToken becomes available (e.g. after login or session restore)
    ever(authController.userToken, (String token) {
      if (token.isNotEmpty) {
        fetchParcels();
      }
    });
  }

  @override
  void onClose() {
    searchController.dispose();
    super.onClose();
  }

  /// Synchronizes assigned delivery manifest and performance metrics from the server.
  Future<void> fetchParcels() async {
    // Pickers have no delivery manifest (and on Lite no picker role at
    // all). Never call the driver parcels endpoint for them — it also
    // used to block the picking tab behind the parcels shimmer.
    if (authController.userRole.value == 'picker') {
      isLoading.value = false;
      return;
    }
    isLoading.value = true;
    var token = authController.userToken.value;

    // If token is empty, await session load first
    if (token.isEmpty) {
      await authController.loadUserSession();
      token = authController.userToken.value;
    }

    if (token.isEmpty) {
      isLoading.value = false;
      return;
    }

    final sequence = ++_fetchSequence;
    final res = await ApiService.fetchParcels(token);
    // A slow older response must not overwrite a newer manifest.
    if (sequence != _fetchSequence) return;
    isLoading.value = false;

    if (res['success'] == true) {
      parcelsList.value = res['parcels'];
      stats.value = res['stats'];
      totalAssigned.value = (res['total_assigned'] as num?)?.toInt() ??
          parcelsList.length;
      _applyFilterAndSearch();
      // Live location is shared only while a parcel is Out for
      // Delivery; this also stops it after the last delivery.
      unawaited(
        LocationService.updateSharingState(
          hasOutForDelivery: parcelsList.any((p) => p.isOutForDelivery),
          token: token,
          isDriver: authController.userRole.value == 'driver',
        ),
      );
    } else {
      if (res['http_status'] == 401) {
        authController.handleSessionExpired();
        return;
      }
      Get.snackbar(
        'Error',
        res['error'] ?? 'Failed to load parcels',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  /// Filters parcels by tracking number, recipient name, delivery street, or phone number.
  void searchParcels(String query) {
    searchQuery.value = query.toLowerCase().trim();
    if (searchController.text != query) {
      searchController.text = query;
      searchController.selection = TextSelection.fromPosition(
        TextPosition(offset: searchController.text.length),
      );
    }
    _applyFilterAndSearch();
  }

  /// Clears active search field and resets filtered list view.
  void clearSearch() {
    searchController.clear();
    searchQuery.value = '';
    _applyFilterAndSearch();
  }

  /// Applies status tab filter ('all', 'Out for Delivery', 'In Transit', 'Delivered', etc.).
  void applyFilter(String filter) {
    activeFilter.value = filter;
    _applyFilterAndSearch();
  }

  void _applyFilterAndSearch() {
    Iterable<ParcelModel> result = parcelsList;
    if (activeFilter.value != 'all') {
      result = result.where((p) => p.status == activeFilter.value);
    }
    if (searchQuery.value.isNotEmpty) {
      final q = searchQuery.value;
      result = result.where(
        (p) =>
            p.trackingNumber.toLowerCase().contains(q) ||
            p.receiverName.toLowerCase().contains(q) ||
            p.receiverAddress.toLowerCase().contains(q) ||
            p.receiverPhone.toLowerCase().contains(q),
      );
    }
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
        if (seqA != null && seqB != null && seqA != seqB) {
          return seqA.compareTo(seqB);
        }
        return a.key.compareTo(b.key);
      });
    filteredParcels.value = indexed.map((e) => e.value).toList();
  }

  /// Submits Proof of Delivery (POD) package to the server or stores it in local encrypted queue.
  ///
  /// Offline Fallback Logic:
  /// - Inspects active network interfaces via [Connectivity].
  /// - If no cellular or Wi-Fi connectivity is detected, immediately serializes the payload
  ///   (including local photo path and base64 signature) and saves it to [OfflineSyncService].
  /// - Returns `true` so UI flow smoothly advances without blocking the courier on the road.
  ///
  /// Online Flow:
  /// - Sends multipart HTTP request to Cheetah API with token authorization.
  /// - Awaits list refresh so COD cash collection and delivered count reflect immediately in the UI.
  Future<bool> submitPod({
    required int parcelId,
    required String trackingNumber,
    required String status,
    required String receiverName,
    required String description,
    String? deliveryOtp,
    bool requiresOtp = false,
    File? photoFile,
    Uint8List? signatureBytes,
    double? cashCollected,
  }) async {
    if (isSubmittingPod.value) return false;
    isSubmittingPod.value = true;
    final token = authController.userToken.value;

    // A delivery record is a legal handover, not merely a status change. Keep
    // the same evidence contract online and offline so a courier cannot create
    // a delivered parcel that lacks a recipient acknowledgement or location.
    if (cashCollected != null && (!cashCollected.isFinite || cashCollected < 0)) {
      Get.snackbar(
        'Validation',
        'Cash collected cannot be negative.',
        snackPosition: SnackPosition.BOTTOM,
      );
      isSubmittingPod.value = false;
      return false;
    }
    if (status == 'Delivered' &&
        requiresOtp &&
        (deliveryOtp == null || deliveryOtp.trim().length != 6)) {
      // Catch a missing/short OTP here, while the customer is still
      // present — not at offline-sync time when it is too late.
      Get.snackbar(
        'Delivery OTP Required',
        'Enter the 6-digit code sent to the customer to complete delivery.',
        snackPosition: SnackPosition.BOTTOM,
      );
      isSubmittingPod.value = false;
      return false;
    }
    if (status == 'Delivered' &&
        (photoFile == null ||
            signatureBytes == null ||
            signatureBytes.isEmpty)) {
      Get.snackbar(
        'Proof of Delivery Required',
        'Capture a delivery photo and the recipient signature before completing delivery.',
        snackPosition: SnackPosition.BOTTOM,
      );
      isSubmittingPod.value = false;
      return false;
    }

    final deliveryCoordinates = status == 'Delivered'
        ? await _captureDeliveryCoordinates()
        : null;
    if (status == 'Delivered' && deliveryCoordinates == null) {
      Get.snackbar(
        'Location Required',
        'Turn on location and try again so the delivery can be geostamped.',
        snackPosition: SnackPosition.BOTTOM,
      );
      isSubmittingPod.value = false;
      return false;
    }

    final clientRequestId =
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
        '${Random.secure().nextInt(1 << 32).toRadixString(36)}';
    final payload = {
      // Queue ownership + idempotency: a queued POD must only ever sync
      // under the rider who captured it, and a retry after a lost
      // response must not record the delivery (or cash) twice.
      'owner_email': authController.userEmail.value.toLowerCase(),
      'client_request_id': clientRequestId,
      'parcelId': parcelId.toString(),
      'trackingNumber': trackingNumber,
      'status': status,
      'receiverName': receiverName,
      'description': description,
      'deliveryOtp': deliveryOtp,
      'photo_path': photoFile?.path,
      'signature_base64': signatureBytes != null
          ? base64Encode(signatureBytes)
          : null,
      'delivery_latitude': deliveryCoordinates?['latitude'],
      'delivery_longitude': deliveryCoordinates?['longitude'],
      // Actual COD cash taken from the receiver; must survive the
      // offline queue so settlement variance is recorded on sync.
      'cash_collected': cashCollected,
    };

    // Check connectivity before initiating network upload
    final connectivityResult = await (Connectivity().checkConnectivity());
    final hasConnection =
        connectivityResult.isNotEmpty &&
        connectivityResult.any((r) => r != ConnectivityResult.none);
    if (!hasConnection) {
      await OfflineSyncService.savePodToQueue(payload);

      Get.snackbar(
        'Offline Mode 📦',
        requiresOtp
            ? 'No internet connection. Delivery saved locally — sync '
                  'within 15 minutes or the customer OTP will expire.'
            : 'No internet connection. Delivery saved locally and will '
                  'auto-sync when online.',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 6),
      );
      isSubmittingPod.value = false;
      return true;
    }

    final res = await ApiService.updateStatusWithPod(
      token: token,
      parcelId: parcelId.toString(),
      trackingNumber: trackingNumber,
      status: status,
      receiverName: receiverName,
      description: description,
      deliveryOtp: deliveryOtp,
      photoFile: photoFile,
      signatureBytes: signatureBytes,
      deliveryLatitude: deliveryCoordinates?['latitude'],
      deliveryLongitude: deliveryCoordinates?['longitude'],
      cashCollected: cashCollected,
      clientRequestId: clientRequestId,
    );

    isSubmittingPod.value = false;

    if (res['success'] == true) {
      Get.snackbar(
        'Success 🎉',
        'Proof of Delivery Submitted & Status Updated!',
        snackPosition: SnackPosition.BOTTOM,
      );
      // Synchronize manifest, COD totals and commission wallet so the
      // Wallet tab is never stale after a delivery.
      await fetchParcels();
      if (Get.isRegistered<WalletController>()) {
        Get.find<WalletController>().fetchWallet();
      }
      return true;
    } else if (res['retryable'] == true) {
      // A timeout or 5xx response may happen after the device has already
      // captured valid evidence. Queue it instead of asking the courier to
      // repeat a delivery or silently losing the proof.
      await OfflineSyncService.savePodToQueue(payload);
      Get.snackbar(
        'Saved for Sync',
        'Delivery proof is encrypted on this device and will retry automatically.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return true;
    } else if (res['http_status'] == 401) {
      // Keep the evidence: queue it for the same rider's next login,
      // then end the dead session.
      await OfflineSyncService.savePodToQueue(payload);
      authController.handleSessionExpired();
      return false;
    } else {
      Get.snackbar(
        'Error',
        res['error'] ?? 'Failed to update status',
        snackPosition: SnackPosition.BOTTOM,
      );
      return false;
    }
  }

  /// Takes a fresh location sample for the legal delivery record. Live fleet
  /// telemetry is not sufficient here because it can be up to 30 seconds old.
  Future<Map<String, double>?> _captureDeliveryCoordinates() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 12),
      );
      if (!position.latitude.isFinite ||
          !position.longitude.isFinite ||
          position.latitude < -90 ||
          position.latitude > 90 ||
          position.longitude < -180 ||
          position.longitude > 180) {
        return null;
      }

      return {'latitude': position.latitude, 'longitude': position.longitude};
    } catch (_) {
      return null;
    }
  }
}
