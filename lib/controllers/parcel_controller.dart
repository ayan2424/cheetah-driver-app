import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../models/parcel_model.dart';
import '../services/api_service.dart';
import '../utils/delivery_notice.dart';
import '../utils/location_policy.dart';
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
  // Pagination (M-11): the server returns one page plus has_more/total.
  // _currentPage is how many pages are currently loaded; a refresh
  // re-fetches that many pages so loaded parcels never disappear.
  var hasMore = false.obs;
  var isLoadingMore = false.obs;
  static const int parcelsPerPage = 100;
  int _currentPage = 1;
  int _loadMoreToken = 0;
  // Last POD failure, shown inside the POD sheet (M-1) so the rider
  // sees why submission failed without losing the captured evidence.
  var lastPodError = ''.obs;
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
  ///
  /// Refresh re-fetches every page the rider has already loaded
  /// (page 1.._currentPage) and swaps the list atomically, so polling
  /// never drops parcels loaded via "Load more" (M-11). A generation +
  /// owner (token/email) guard discards responses that arrive after a
  /// logout/login or a newer fetch started (C-6 stale-response guard).
  Future<void> fetchParcels() async {
    final sequence = ++_fetchSequence;
    // Pickers have no delivery manifest (and on Lite no picker role at
    // all). Never call the driver parcels endpoint for them — it also
    // used to block the picking tab behind the parcels shimmer. The
    // sequence bump above also invalidates any in-flight driver fetch.
    if (authController.userRole.value == 'picker') {
      isLoading.value = false;
      return;
    }
    isLoading.value = true;
    try {
      var token = authController.userToken.value;

      // If token is empty, await session load first
      if (token.isEmpty) {
        await authController.loadUserSession();
        token = authController.userToken.value;
      }

      if (token.isEmpty || sequence != _fetchSequence) {
        return;
      }
      final ownerEmail = authController.userEmail.value.trim().toLowerCase();
      bool stillCurrent() =>
          sequence == _fetchSequence &&
          authController.userToken.value == token &&
          authController.userEmail.value.trim().toLowerCase() == ownerEmail;

      final targetPages = _currentPage < 1 ? 1 : _currentPage;
      final collected = <ParcelModel>[];
      final seenIds = <int>{};
      Map<String, dynamic>? firstPage;
      Map<String, dynamic>? lastPage;
      var moreAvailable = false;
      var pagesFetched = 0;

      for (var page = 1; page <= targetPages; page++) {
        final res = await ApiService.fetchParcels(
          token,
          page: page,
          perPage: parcelsPerPage,
        );
        // A slow older response, or one captured under a previous
        // rider's session, must not overwrite the current manifest.
        if (!stillCurrent()) return;
        if (res['success'] != true) {
          if (res['http_status'] == 401) {
            authController.handleSessionExpired();
            return;
          }
          // Keep the previously loaded list untouched on failure —
          // applying a partial refresh would drop loaded parcels.
          Get.snackbar(
            'Error',
            res['error'] ?? 'Failed to load parcels',
            snackPosition: SnackPosition.BOTTOM,
          );
          return;
        }
        firstPage ??= res;
        lastPage = res;
        pagesFetched = page;
        for (final parcel in (res['parcels'] as List<ParcelModel>)) {
          if (seenIds.add(parcel.id)) collected.add(parcel);
        }
        moreAvailable = res['has_more'] == true;
        if (!moreAvailable) break;
      }

      if (!stillCurrent() || firstPage == null) return;
      parcelsList.value = collected;
      // Stats are a server-wide aggregate repeated on every page;
      // the last page fetched carries the freshest copy.
      stats.value = lastPage?['stats'] ?? firstPage['stats'];
      totalAssigned.value =
          _parseCount(firstPage['total'] ?? firstPage['total_assigned']) ??
          collected.length;
      hasMore.value = moreAvailable;
      _currentPage = pagesFetched < 1 ? 1 : pagesFetched;
      _applyFilterAndSearch();
      _reevaluateLocationSharing(token);
    } finally {
      if (sequence == _fetchSequence) {
        isLoading.value = false;
      }
    }
  }

  /// Loads and appends the next page of assigned parcels (M-11).
  /// Search/filter then run over everything loaded so far.
  Future<void> loadMoreParcels() async {
    if (!hasMore.value || isLoadingMore.value || isLoading.value) return;
    if (authController.userRole.value == 'picker') return;
    final token = authController.userToken.value;
    if (token.isEmpty) return;
    final ownerEmail = authController.userEmail.value.trim().toLowerCase();
    final sequence = _fetchSequence;
    final loadToken = ++_loadMoreToken;
    isLoadingMore.value = true;
    try {
      final nextPage = _currentPage + 1;
      final res = await ApiService.fetchParcels(
        token,
        page: nextPage,
        perPage: parcelsPerPage,
      );
      // Discard if a refresh/logout/login superseded this request.
      if (sequence != _fetchSequence ||
          authController.userToken.value != token ||
          authController.userEmail.value.trim().toLowerCase() != ownerEmail) {
        return;
      }
      if (res['success'] != true) {
        if (res['http_status'] == 401) {
          authController.handleSessionExpired();
          return;
        }
        Get.snackbar(
          'Error',
          res['error'] ?? 'Failed to load more parcels',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }
      final seenIds = parcelsList.map((p) => p.id).toSet();
      final additions = (res['parcels'] as List<ParcelModel>)
          .where((p) => seenIds.add(p.id))
          .toList();
      parcelsList.value = [...parcelsList, ...additions];
      // Keep the server-wide stats fresh from this page too, and
      // re-evaluate live-location sharing: the active delivery may
      // only become visible (or finish) on a later page (H12).
      if (res['stats'] is ParcelStats) stats.value = res['stats'];
      totalAssigned.value =
          _parseCount(res['total'] ?? res['total_assigned']) ??
          totalAssigned.value;
      hasMore.value = res['has_more'] == true;
      _currentPage = nextPage;
      _applyFilterAndSearch();
      _reevaluateLocationSharing(token);
    } finally {
      if (loadToken == _loadMoreToken) {
        isLoadingMore.value = false;
      }
    }
  }

  /// Live location is shared only while a parcel is Out for
  /// Delivery; this also stops it after the last delivery. Judged
  /// by the server-wide active count, not only loaded rows, so an
  /// active delivery beyond the first page still starts sharing
  /// (Astra H12). Consent and stop conditions stay inside
  /// [LocationService.updateSharingState].
  void _reevaluateLocationSharing(String token) {
    unawaited(
      LocationService.updateSharingState(
        hasOutForDelivery: hasActiveOutForDelivery(
          serverOutForDeliveryCount: stats.value.hasActiveCount
              ? stats.value.outForDelivery
              : null,
          loadedParcels: parcelsList,
        ),
        token: token,
        isDriver: authController.userRole.value == 'driver',
      ),
    );
  }

  /// Server counts may arrive as int, double or numeric string (M-7).
  static int? _parseCount(dynamic value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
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
    File? photoFile,
    Uint8List? signatureBytes,
    double? cashCollected,
    double? expectedAtCapture,
  }) async {
    if (isSubmittingPod.value) {
      lastPodError.value =
          'Another update is already in progress. Please wait.';
      return false;
    }
    lastPodError.value = '';
    // try/finally (M-2): the submitting flag must reset even when
    // connectivity checks, GPS capture or queue saving throw —
    // otherwise every later POD silently fails until app restart.
    try {
      return await _submitPodInner(
        parcelId: parcelId,
        trackingNumber: trackingNumber,
        status: status,
        receiverName: receiverName,
        description: description,
        deliveryOtp: deliveryOtp?.trim(),
        photoFile: photoFile,
        signatureBytes: signatureBytes,
        cashCollected: cashCollected,
        expectedAtCapture: expectedAtCapture,
      );
    } catch (_) {
      lastPodError.value =
          'Something went wrong while submitting. Your photo, '
          'signature and entries are still here — please try again.';
      Get.snackbar(
        'Error',
        lastPodError.value,
        snackPosition: SnackPosition.BOTTOM,
      );
      return false;
    } finally {
      isSubmittingPod.value = false;
    }
  }

  Future<bool> _submitPodInner({
    required int parcelId,
    required String trackingNumber,
    required String status,
    required String receiverName,
    required String description,
    String? deliveryOtp,
    File? photoFile,
    Uint8List? signatureBytes,
    double? cashCollected,
    double? expectedAtCapture,
  }) async {
    if (isSubmittingPod.value) return false;
    if (parcelsList.any((p) => p.id == parcelId && p.paymentHeld)) {
      lastPodError.value = 'Stop delivery and collection. Contact dispatch.';
      Get.snackbar('Payment Review', lastPodError.value);
      return false;
    }
    isSubmittingPod.value = true;
    final token = authController.userToken.value;

    // A delivery record is a legal handover, not merely a status change. Keep
    // the same evidence contract online and offline so a courier cannot create
    // a delivered parcel that lacks a recipient acknowledgement or location.
    if (cashCollected != null &&
        (!cashCollected.isFinite || cashCollected < 0)) {
      Get.snackbar(
        'Validation',
        'Cash collected cannot be negative.',
        snackPosition: SnackPosition.BOTTOM,
      );
      lastPodError.value = 'Cash collected cannot be negative.';
      return false;
    }
    if (status == 'Delivered' &&
        !RegExp(r'^[0-9]{6}$').hasMatch(deliveryOtp?.trim() ?? '')) {
      // Catch a missing/short OTP here, while the customer is still
      // present — not at offline-sync time when it is too late.
      Get.snackbar(
        'Delivery OTP Required',
        'Enter the 6-digit code sent to the customer to complete delivery.',
        snackPosition: SnackPosition.BOTTOM,
      );
      lastPodError.value =
          'Enter the 6-digit code sent to the customer to complete delivery.';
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
      lastPodError.value =
          'Capture a delivery photo and the recipient signature before completing delivery.';
      return false;
    }

    final deliveryCoordinates = status == 'Delivered'
        ? await _captureDeliveryCoordinates()
        : null;
    if (status == 'Delivered' && deliveryCoordinates == null) {
      const message = 'Turn on location, disable mock locations and retry with a fresh GPS fix.';
      Get.snackbar('Location Required', message, snackPosition: SnackPosition.BOTTOM);
      lastPodError.value = message;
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
      'expected_cash_at_capture': expectedAtCapture,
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
        status == 'Delivered'
            ? 'Proof saved locally. Delivery is unconfirmed until sync. '
                  'The recipient code expires 15 minutes after issue.'
            : 'No internet connection. Delivery saved locally and will '
                  'auto-sync when online.',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 6),
      );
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
      expectedAtCapture: expectedAtCapture,
      clientRequestId: clientRequestId,
    );

    if (res['success'] == true) {
      final unconfirmed = deliveryCodeUnconfirmed(status, res);
      Get.snackbar(
        unconfirmed ? 'Check delivery code' : 'Status updated',
        unconfirmed
            ? deliveryCodeWarning
            : status == 'Delivered'
            ? 'Delivery recorded.'
            : 'Parcel status saved.',
        snackPosition: SnackPosition.BOTTOM,
      );
      // Synchronize manifest, COD totals and commission wallet so the
      // Wallet tab is never stale after a delivery.
      try {
        await fetchParcels();
      } catch (_) {
        // The delivery is recorded; a refresh failure only means the
        // list catches up on the next poll.
      }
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
      lastPodError.value =
          'Your session expired. This delivery proof is saved on the '
          'device and will sync after you sign in again.';
      authController.handleSessionExpired();
      return false;
    } else {
      lastPodError.value = (res['error'] ?? 'Failed to update status')
          .toString();
      Get.snackbar(
        'Error',
        lastPodError.value,
        snackPosition: SnackPosition.BOTTOM,
      );
      return false;
    }
  }

  /// Takes a fresh location sample for the delivery record. Live fleet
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
      if (!usableLocationSample(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracy: position.accuracy,
        isMocked: position.isMocked,
        sampledAt: position.timestamp,
        now: DateTime.now(),
        delivery: true,
      )) {
        return null;
      }

      return {'latitude': position.latitude, 'longitude': position.longitude};
    } catch (_) {
      return null;
    }
  }
}
