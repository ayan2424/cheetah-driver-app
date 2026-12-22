import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../controllers/auth_controller.dart';
import '../utils/constants.dart';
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
  static bool _consentDeclinedThisSession = false;
  static bool _consentDialogShowing = false;
  static Timer? _heartbeatTimer;
  static String _activeToken = '';
  static DateTime? _lastSentAt;

  static const String _consentPrefsKey = 'location_sharing_consent_v1';
  static const Duration _minSendInterval = Duration(seconds: 20);

  static bool get isSharingActive => _sharingActive;

  /// Keeps the sharing token current after password-change rotation.
  static void updateToken(String token) {
    if (_sharingActive && token.isNotEmpty) _activeToken = token;
  }

  /// Single entry point used by the parcel/auth flow whenever the
  /// rider's manifest or session changes. Safe to call repeatedly.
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
    if (_consentDeclinedThisSession) {
      _activeToken = '';
      return;
    }
    if (!await _ensureConsent()) {
      _activeToken = '';
      return;
    }
    if (!await checkAndEnforceLocationState()) {
      // GPS/permission problem: the rider saw a dismissible notice.
      // Sharing stays off until the next manifest refresh retries.
      await _sendGpsOffStatus(token);
      _activeToken = '';
      return;
    }
    _sharingActive = true;
    _listenToGpsHardware();
    await _sendCurrentLocation();
    _startPositionStream();
    // Heartbeat: a stationary rider produces no position-stream events
    // (25m distance filter), so re-send every 60s to keep the customer
    // map fresh instead of frozen-but-"live".
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_sharingActive) _sendCurrentLocation();
    });
  }

  /// Stops sharing (logout / session expiry). Sends `gps_enabled = 0`
  /// first when a session token is still available.
  static Future<void> stopLiveLocationTracking() async {
    await _stopSharing();
    _consentDeclinedThisSession = false;
  }

  static Future<void> _stopSharing() async {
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
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_consentPrefsKey) == true) return true;
    if (_consentDialogShowing) return false;
    _consentDialogShowing = true;

    final accepted = await Get.dialog<bool>(
      AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        title: const Text('Share live location during delivery?'),
        content: Text(
          'While a parcel is Out for Delivery, ${AppConstants.companyName} '
          'shares your live location with dispatch and with the customer '
          'waiting for that parcel, including when the app is in the '
          'background. Sharing stops automatically after your last '
          'delivery. It is never shared for warehouse picking or while '
          'you have no active delivery.',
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
    if (accepted == true) {
      await prefs.setBool(_consentPrefsKey, true);
      return true;
    }
    _consentDeclinedThisSession = true;
    Get.snackbar(
      'Live location off',
      'Customers will not see your live position on the map. '
          'You can enable sharing by restarting the app and accepting '
          'the location notice.',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 5),
    );
    return false;
  }

  static void _listenToGpsHardware() {
    _serviceStatusSubscription?.cancel();
    _serviceStatusSubscription = Geolocator.getServiceStatusStream().listen((
      ServiceStatus status,
    ) {
      if (!_sharingActive) return;
      if (status == ServiceStatus.disabled) {
        _sendGpsOffStatus(_activeToken);
        _showGpsOffDialog();
      } else if (status == ServiceStatus.enabled) {
        if (_isGpsDialogShowing && Get.isDialogOpen == true) {
          Get.back();
          _isGpsDialogShowing = false;
        }
        _sendCurrentLocation();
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

  static void _startPositionStream() {
    _positionSubscription?.cancel();
    _positionSubscription =
        Geolocator.getPositionStream(
          locationSettings: _locationSettings(),
        ).listen(
          (position) => _sendPosition(position),
          onError: (Object e) {
            if (kDebugMode) print('Location stream error: $e');
          },
        );
  }

  static Future<void> _sendCurrentLocation() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 8),
      );
      await _sendPosition(position, force: true);
    } catch (e) {
      if (kDebugMode) print('Could not sample current location: $e');
    }
  }

  static Future<void> _sendPosition(
    Position position, {
    bool force = false,
  }) async {
    if (!_sharingActive || _activeToken.isEmpty || _isSendingLocation) {
      return;
    }
    if (position.latitude == 0 && position.longitude == 0) return;
    final now = DateTime.now();
    if (!force &&
        _lastSentAt != null &&
        now.difference(_lastSentAt!) < _minSendInterval) {
      return;
    }
    _isSendingLocation = true;
    try {
      final res = await ApiService.updateLocation(
        token: _activeToken,
        latitude: position.latitude,
        longitude: position.longitude,
        gpsEnabled: 1,
      );
      if (res['success'] == true) _lastSentAt = now;
      if (res['http_status'] == 401 &&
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
    if (token.isEmpty) return;
    try {
      await ApiService.updateLocation(token: token, gpsEnabled: 0);
    } catch (e) {
      if (kDebugMode) print('Error sending GPS off status: $e');
    }
  }

  static void _dismissDialogs() {
    if ((_isGpsDialogShowing || _isPermissionDialogShowing) &&
        Get.isDialogOpen == true) {
      Get.back();
    }
    _isGpsDialogShowing = false;
    _isPermissionDialogShowing = false;
  }

  /// Dismissible notice — the rider can keep working (e.g. finish the
  /// POD) even with GPS off; only the live map is affected.
  static void _showGpsOffDialog() {
    if (_isGpsDialogShowing) return;
    _isGpsDialogShowing = true;
    Get.dialog(
      AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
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
