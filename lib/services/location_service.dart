import '../utils/ping_queue.dart';
import '../utils/driver_safety.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../controllers/auth_controller.dart';
import '../utils/constants.dart';
import '../utils/location_policy.dart';
import 'api_service.dart';

/// [LocationService] shares the rider's live position with the server
/// ONLY while the rider has at least one parcel Out for Delivery.
///
/// Why: the customer live-map on the server only ever shows the rider
/// during the delivery leg, so collecting GPS at any other time (before
/// dispatch, after the last delivery, or for warehouse pickers) would be
/// tracking without a purpose. Sharing therefore starts when the first
/// parcel goes Out for Delivery and stops — with an explicit
/// `gps_enabled = 0` ping — when the last one is Delivered/Returned.
///
/// Background behaviour: while sharing, positions come from
/// [Geolocator.getPositionStream] with an Android foreground-service
/// notification and iOS background location updates enabled, so the
/// customer map keeps moving when the rider switches to a navigation
/// app or locks the phone. Sends are throttled to at most one every
/// 20 seconds to protect battery and data.
class LocationService {
  static StreamSubscription<Position>? _positionSubscription;
  static StreamSubscription<ServiceStatus>? _serviceStatusSubscription;
  static bool _sharingActive = false;
  static bool _isSendingLocation = false;
  static bool _isGpsDialogShowing = false;
  static bool _isPermissionDialogShowing = false;
  static bool _consentDialogShowing = false;
  static Timer? _heartbeatTimer;
  static final _pending = PingQueue<Position>();
  static Timer? _retry;
  static int _pingEpoch = 0;

  static void _discardRetry() {
    _pingEpoch++;
    _retry?.cancel();
    _retry = null;
    _pending.clear();
  }

  static Future<void> _retryPending(int generation, int epoch) async {
    if (epoch != _pingEpoch || generation != _generation || !_sharingActive) {
      return;
    }
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return;
      }
      if (epoch != _pingEpoch || generation != _generation || !_sharingActive) {
        return;
      }
      final point = _pending.take(DateTime.now(), generation);
      if (point != null) {
        await _sendPosition(point, generation, force: true, retry: true);
      }
    } finally {
      if (epoch == _pingEpoch) _pending.clear();
    }
  }

  static String _activeToken = '';
  static DateTime? _lastSentAt;

  /// Generation guard (audit C-7): bumped on every stop/logout. A
  /// start that was awaiting consent/permission while logout ran
  /// sees a stale generation and must not begin sharing with the
  /// old rider's token.
  static int _generation = 0;

  /// In-flight start, so concurrent calls (90s poll + resume +
  /// fetch) join one start instead of opening two streams/dialogs.
  static Future<void>? _starting;

  /// Rider who declined consent this session (rider-level, not
  /// device-level: the next rider on this phone still gets the
  /// disclosure). Cleared on logout.
  static String _declinedOwnerEmail = '';

  /// Legacy device-level consent key. Ignored on purpose: it cannot
  /// prove WHICH rider consented, so every rider sees the disclosure
  /// once under their own per-rider key.
  static const String _legacyConsentPrefsKey = 'location_sharing_consent_v1';
  static const Duration _minSendInterval = Duration(seconds: 20);

  static String _consentPrefsKeyFor(String email) =>
      'location_sharing_consent_v2_$email';

  static String _currentRiderEmail() {
    if (Get.isRegistered<AuthController>()) {
      return Get.find<AuthController>().userEmail.value.trim().toLowerCase();
    }
    return '';
  }

  static bool get isSharingActive => _sharingActive;

  /// Keeps the sharing token current after password-change rotation.
  static void updateToken(String token) {
    if ((_sharingActive || _starting != null) && token.isNotEmpty) {
      _activeToken = token;
    }
  }

  /// Whether the signed-in rider has consented to live-location
  /// sharing. For the Profile settings toggle.
  static Future<bool> hasConsent() async {
    final email = _currentRiderEmail();
    if (email.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_consentPrefsKeyFor(email)) == true;
  }

  /// Settings toggle handler: grant or revoke this rider's consent.
  /// Revoking stops sharing immediately (with the gps_enabled=0
  /// ping) and prevents re-asking until the rider turns it back on
  /// or signs in again. Granting persists consent; sharing itself
  /// resumes on the next manifest refresh while Out for Delivery.
  static Future<void> setSharingConsent(bool enabled) async {
    final email = _currentRiderEmail();
    if (email.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (enabled) {
      await prefs.setBool(_consentPrefsKeyFor(email), true);
      if (_declinedOwnerEmail == email) _declinedOwnerEmail = '';
    } else {
      await prefs.remove(_consentPrefsKeyFor(email));
      _declinedOwnerEmail = email;
      await _stopSharing();
    }
  }

  /// Single entry point used by the parcel/auth flow whenever the
  /// rider's manifest or session changes. Safe to call repeatedly
  /// and concurrently: concurrent starts join one in-flight start,
  /// and a stop/logout during the consent/permission awaits cancels
  /// the pending start via the generation guard (audit C-7).
  static Future<void> updateSharingState({
    required bool hasOutForDelivery,
    required String token,
    required bool isDriver,
  }) async {
    if (!isDriver || token.isEmpty || !hasOutForDelivery) {
      await _stopSharing();
      return;
    }
    _activeToken = token;
    if (_sharingActive) return;
    final inFlight = _starting;
    if (inFlight != null) return inFlight;
    final generation = _generation;
    final start = _startSharing(generation);
    _starting = start;
    try {
      await start;
    } finally {
      if (identical(_starting, start)) _starting = null;
    }
  }

  static Future<void> _startSharing(int generation) async {
    bool isCurrent() => generation == _generation && _activeToken.isNotEmpty;

    if (_declinedOwnerEmail.isNotEmpty &&
        _declinedOwnerEmail == _currentRiderEmail()) {
      if (isCurrent()) _activeToken = '';
      return;
    }
    if (!await _ensureConsent()) {
      if (isCurrent()) _activeToken = '';
      return;
    }
    if (!isCurrent()) return;
    if (!await checkAndEnforceLocationState()) {
      // GPS/permission problem: the rider saw a dismissible notice.
      // Sharing stays off until the next manifest refresh retries.
      if (isCurrent()) {
        await _sendGpsOffStatus(_activeToken);
        _activeToken = '';
      }
      return;
    }
    if (!isCurrent()) return;
    _sharingActive = true;
    _listenToGpsHardware(generation);
    await _sendCurrentLocation(generation);
    if (!isCurrent()) {
      // Logout/stop raced the first fix: tear down anything this
      // start created so no stream outlives the session.
      _sharingActive = false;
      await _serviceStatusSubscription?.cancel();
      _serviceStatusSubscription = null;
      return;
    }
    _startPositionStream(generation);
    // Heartbeat: a stationary rider produces no position-stream events
    // (25m distance filter), so re-send every 60s to keep the customer
    // map fresh instead of frozen-but-"live".
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_sharingActive && generation == _generation) {
        if (_positionSubscription == null) _startPositionStream(generation);
        _sendCurrentLocation(generation);
      }
    });
  }

  /// Stops sharing (logout / session expiry). Sends `gps_enabled = 0`
  /// first when a session token is still available.
  static Future<void> stopLiveLocationTracking() async {
    await _stopSharing();
    _declinedOwnerEmail = '';
  }

  static Future<void> _stopSharing() async {
    // Invalidate any in-flight start FIRST, synchronously, so it
    // cannot resurrect sharing after this stop completes.
    _generation++;
    _discardRetry();
    drivingGuard.reset();
    final wasActive = _sharingActive;
    final token = _activeToken;
    _sharingActive = false;
    _activeToken = '';
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _lastSentAt = null;
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    await _serviceStatusSubscription?.cancel();
    _serviceStatusSubscription = null;
    _dismissDialogs();
    if (wasActive && token.isNotEmpty) {
      await _sendGpsOffStatus(token);
    }
  }

  /// Prominent disclosure shown once before the first share, as the
  /// Play Store / App Store require for background location. The rider
  /// can decline; the customer map then simply shows no live position.
  static Future<bool> _ensureConsent() async {
    final email = _currentRiderEmail();
    final prefs = await SharedPreferences.getInstance();
    // Drop the legacy device-level flag: it does not identify which
    // rider consented (audit C-7).
    await prefs.remove(_legacyConsentPrefsKey);
    if (email.isNotEmpty && prefs.getBool(_consentPrefsKeyFor(email)) == true) {
      return true;
    }
    if (_consentDialogShowing) return false;
    _consentDialogShowing = true;
    final generationAtDialog = _generation;

    final accepted = await Get.dialog<bool>(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Share live location during delivery?'),
        content: SingleChildScrollView(
          child: Text(
            'While a parcel is Out for Delivery, ${AppConstants.companyName} '
            'shares your live location with dispatch and with the customer '
            'waiting for that parcel, including when the app is in the '
            'background. Sharing stops automatically after your last '
            'delivery. It is never shared for warehouse picking or while '
            'you have no active delivery. '
            'For continuous updates, allow background location and battery use. '
            'After a restart or forced stop, reopen the app and check pending deliveries.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Not now'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Share during delivery'),
          ),
        ],
      ),
      barrierDismissible: true,
    );

    _consentDialogShowing = false;
    if (generationAtDialog != _generation) {
      // Logout/stop dismissed the disclosure: that is not a decline
      // by this rider, and must not block their next session.
      return false;
    }
    if (accepted == true) {
      if (email.isNotEmpty) {
        await prefs.setBool(_consentPrefsKeyFor(email), true);
      }
      return true;
    }
    _declinedOwnerEmail = email;
    Get.snackbar(
      'Live location off',
      'Customers will not see your live position on the map. '
          'You can enable sharing later from Profile settings.',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 5),
    );
    return false;
  }

  static void _listenToGpsHardware(int generation) {
    _serviceStatusSubscription?.cancel();
    _serviceStatusSubscription = Geolocator.getServiceStatusStream().listen((
      ServiceStatus status,
    ) {
      if (!_sharingActive || generation != _generation) return;
      if (status == ServiceStatus.disabled) {
        _sendGpsOffStatus(_activeToken);
        _showGpsOffDialog();
      } else if (status == ServiceStatus.enabled) {
        if (_isGpsDialogShowing && Get.isDialogOpen == true) {
          Get.back();
          _isGpsDialogShowing = false;
        }
        _sendCurrentLocation(generation);
      }
    });
  }

  /// Verifies GPS + permission, but only while sharing is relevant.
  /// Outside an active delivery this is a no-op so pickers and idle
  /// riders are never blocked by a location dialog.
  static Future<bool> checkAndEnforceLocationState() async {
    // Called from updateSharingState before _sharingActive flips on, and
    // from app-resume. Only enforce when a delivery is in progress.
    if (!_sharingActive && _activeToken.isEmpty) return true;

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _showGpsOffDialog();
      return false;
    }
    if (_isGpsDialogShowing && Get.isDialogOpen == true) {
      Get.back();
      _isGpsDialogShowing = false;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _showPermissionDialog(
        isPermanent: permission == LocationPermission.deniedForever,
      );
      return false;
    }
    if (_isPermissionDialogShowing && Get.isDialogOpen == true) {
      Get.back();
      _isPermissionDialogShowing = false;
    }
    return true;
  }

  static LocationSettings _locationSettings() {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
        intervalDuration: _minSendInterval,
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: '${AppConstants.appName} — delivery in progress',
          notificationText:
              'Sharing your live location with dispatch and the customer '
              'until this delivery is complete.',
          enableWakeLock: true,
        ),
      );
    }
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: 25,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 25,
    );
  }

  static void _startPositionStream(int generation) {
    if (!_sharingActive || generation != _generation) return;
    _positionSubscription?.cancel();
    _positionSubscription =
        Geolocator.getPositionStream(
          locationSettings: _locationSettings(),
        ).listen(
          (position) => _sendPosition(position, generation),
          onDone: () {
            if (_sharingActive && generation == _generation) {
              _positionSubscription = null;
            }
          },
          onError: (Object e) {
            if (kDebugMode) print('Location stream error: $e');
          },
        );
  }

  static Future<void> _sendCurrentLocation(int generation) async {
    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 8),
      );
      await _sendPosition(position, generation, force: true);
    } catch (e) {
      if (kDebugMode) print('Could not sample current location: $e');
    }
  }

  static Future<void> _sendPosition(
    Position position,
    int generation, {
    bool force = false,
    bool retry = false,
  }) async {
    if (!_sharingActive || generation != _generation || _activeToken.isEmpty) {
      return;
    }
    final token = _activeToken;
    final now = DateTime.now();
    if (!usableLocationSample(
      latitude: position.latitude,
      longitude: position.longitude,
      accuracy: position.accuracy,
      isMocked: position.isMocked,
      sampledAt: position.timestamp,
      now: now,
      delivery: false,
    )) {
      return;
    }
    drivingGuard.sample(
      position.speed,
      position.accuracy,
      position.timestamp,
      now,
    );
    if (_isSendingLocation) return;
    if (!force &&
        _lastSentAt != null &&
        now.difference(_lastSentAt!) < _minSendInterval) {
      return;
    }
    _discardRetry();
    final epoch = _pingEpoch;
    _isSendingLocation = true;
    try {
      final res = await ApiService.updateLocation(
        token: token,
        latitude: position.latitude,
        longitude: position.longitude,
        gpsEnabled: 1,
      );
      if (res['success'] == true && generation == _generation) {
        _lastSentAt = now;
      } else if (!retry &&
          res['transport_failure'] == true &&
          generation == _generation &&
          epoch == _pingEpoch &&
          _sharingActive) {
        _pending.put(position, position.timestamp, generation);
        _retry = Timer(const Duration(seconds: 8), () async {
          try {
            await _retryPending(generation, epoch);
          } catch (_) {
            // Permission or device state changed. Wait for a fresh fix.
          }
        });
      }
      // A 401 for a PREVIOUS rider's token must never log out the
      // rider who signed in after them.
      if (res['http_status'] == 401 &&
          generation == _generation &&
          Get.isRegistered<AuthController>()) {
        await Get.find<AuthController>().handleSessionExpired();
      }
    } catch (e) {
      if (kDebugMode) print('Error sending location: $e');
    } finally {
      _isSendingLocation = false;
    }
  }

  /// Explicit GPS-off ping so dispatch/customer map stop showing a
  /// stale position as live.
  static Future<void> _sendGpsOffStatus(String token) async {
    _discardRetry();
    if (token.isEmpty) return;
    try {
      await ApiService.updateLocation(token: token, gpsEnabled: 0);
    } catch (e) {
      if (kDebugMode) print('Error sending GPS off status: $e');
    }
  }

  static void _dismissDialogs() {
    if ((_isGpsDialogShowing ||
            _isPermissionDialogShowing ||
            _consentDialogShowing) &&
        Get.isDialogOpen == true) {
      Get.back();
    }
    _isGpsDialogShowing = false;
    _isPermissionDialogShowing = false;
    _consentDialogShowing = false;
  }

  /// Dismissible notice — the rider can keep working (e.g. finish the
  /// POD) even with GPS off; only the live map is affected.
  static void _showGpsOffDialog() {
    if (_isGpsDialogShowing) return;
    _isGpsDialogShowing = true;
    Get.dialog(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('GPS is turned off'),
        content: Text(
          '${AppConstants.companyName} cannot share your live location '
          'with the customer while GPS is off. Turn location on to '
          'resume live tracking for this delivery.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              _isGpsDialogShowing = false;
              Get.back();
            },
            child: const Text('Later'),
          ),
          ElevatedButton(
            onPressed: () async {
              await Geolocator.openLocationSettings();
              _isGpsDialogShowing = false;
              if (Get.isDialogOpen == true) Get.back();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Turn on GPS'),
          ),
        ],
      ),
      barrierDismissible: true,
    ).then((_) => _isGpsDialogShowing = false);
  }

  static void _showPermissionDialog({required bool isPermanent}) {
    if (_isPermissionDialogShowing) return;
    _isPermissionDialogShowing = true;
    Get.dialog(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Location permission needed'),
        content: Text(
          isPermanent
              ? 'Location permission is blocked in device settings. '
                    'Allow location for this app so customers can see '
                    'your live position during delivery.'
              : 'Allow location access so customers can see your live '
                    'position while their parcel is Out for Delivery.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              _isPermissionDialogShowing = false;
              Get.back();
            },
            child: const Text('Later'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (isPermanent) {
                await Geolocator.openAppSettings();
              } else {
                await Geolocator.requestPermission();
              }
              _isPermissionDialogShowing = false;
              if (Get.isDialogOpen == true) Get.back();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: Text(isPermanent ? 'Open app settings' : 'Allow location'),
          ),
        ],
      ),
      barrierDismissible: true,
    ).then((_) => _isPermissionDialogShowing = false);
  }
}
