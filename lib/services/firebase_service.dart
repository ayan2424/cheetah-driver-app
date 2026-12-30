import '../utils/driver_safety.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../controllers/auth_controller.dart';
import '../utils/constants.dart';
import '../utils/device_access.dart';

/// Top-level background message handler required by Firebase Cloud Messaging (FCM).
/// Must be registered as an entry point for Dart VM background execution isolates.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  // No payload logging: notification data can contain tracking numbers.
}

/// [FirebaseService] provides push notification lifecycle management for couriers.
///
/// Fault-Tolerant Standalone Architecture:
/// - Designed specifically for marketplace distribution: if buyers deploy Cheetah without Firebase
///   configuration (`google-services.json` / `GoogleService-Info.plist`), the app gracefully catches
///   initialization failures leave the manifest available without push.
/// - When Firebase is configured, it registers background handlers, requests Android 13+ / iOS
///   notification permissions, listens to token rotation, and syncs device tokens to `update_fcm_token.php`.
class FirebaseService {
  static bool isAvailable = false;
  static String? fcmToken;

  /// Set the moment logout/session-expiry begins, BEFORE any await.
  /// While true, token-refresh events must never re-register this
  /// device for the signed-out rider's pushes (audit M-15).
  static bool _signedOut = false;
  static int _generation = 0;

  static bool _listenersAttached = false;

  /// Retained so listeners are never duplicated or GC'd; attached
  /// exactly once in [_setupFcm].
  static final List<StreamSubscription<dynamic>> _subscriptions = [];

  static bool get _isSignedIn =>
      !_signedOut &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().userToken.value.isNotEmpty;

  /// Initializes Firebase Core & FCM listeners with crash-safe
  /// fallback to Standalone Mode. Deliberately does NOT request
  /// notification permission here: that happens after login, with an
  /// explanation, via [onLogin] — never on the first screen before
  /// the rider knows why (audit part 3, P-4).
  static Future<void> init() async {
    if (_listenersAttached) return;
    try {
      await Firebase.initializeApp();
      isAvailable = true;

      // Register background handler
      FirebaseMessaging.onBackgroundMessage(
        _firebaseMessagingBackgroundHandler,
      );

      await _setupFcm();
    } catch (e) {
      isAvailable = false;
      if (kDebugMode) {
        debugPrint('Firebase unavailable. Using standalone mode.');
      }
    }
  }

  /// Attaches FCM listeners once. Permission + token registration
  /// wait for [onLogin].
  static Future<void> _setupFcm() async {
    if (!isAvailable || _listenersAttached) return;
    _listenersAttached = true;

    try {
      final messaging = FirebaseMessaging.instance;

      // Foreground messages: banner + manifest refresh, but only
      // while a rider is signed in — never on the login screen.
      _subscriptions.add(
        FirebaseMessaging.onMessage.listen((RemoteMessage message) {
          if (!_isSignedIn) return;
          // Refresh silently during motion. The current manifest is visible on stop.
          if (!drivingGuard.active.value) _showForegroundNotification(message);
          _refreshManifest();
        }),
      );

      // Token rotation: re-register only for a signed-in rider. After
      // logout this must stay silent or the signed-out rider keeps
      // receiving assignment pushes on this phone (audit M-15).
      _subscriptions.add(
        messaging.onTokenRefresh.listen((newToken) {
          if (!_isSignedIn) return;
          fcmToken = newToken;
          syncTokenWithBackend();
        }),
      );

      // Message opened from the OS notification bar, or the push
      // that cold-started the app: refresh the manifest so the new
      // assignment is visible immediately.
      _subscriptions.add(
        FirebaseMessaging.onMessageOpenedApp.listen((_) {
          if (_isSignedIn) _refreshManifest();
        }),
      );
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null && _isSignedIn) {
        _refreshManifest();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('FCM setup unavailable.');
    }
  }

  /// Called after a successful login (and only then): explains why
  /// notifications matter, asks for permission if not yet decided,
  /// then registers the device token for this rider.
  static Future<void> onLogin(String apiToken) async {
    final generation = ++_generation;
    _signedOut = false;
    if (!isAvailable) return;
    await _requestPermissionWithRationale();
    if (generation != _generation || !_isSignedIn) return;
    await syncTokenWithBackend(apiToken);
  }

  static Future<void> _requestPermissionWithRationale() async {
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.getNotificationSettings();
      final status = settings.authorizationStatus;
      if (status == AuthorizationStatus.authorized ||
          status == AuthorizationStatus.provisional) {
        return;
      }
      // Ask once with an explanation; if the rider declined before,
      // do not nag on every login (they can enable it in device
      // settings). The system prompt itself also only shows once.
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('notification_permission_asked_v1') == true) {
        return;
      }
      final accepted = await Get.dialog<bool>(
        AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: const Text('Get assignment alerts?'),
          content: Text(
            '${AppConstants.companyName} can notify you when dispatch '
            'assigns a new parcel or changes your route, so you do '
            'not miss work while the app is in the background.',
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
              child: const Text('Enable alerts'),
            ),
          ],
        ),
        barrierDismissible: true,
      );
      await prefs.setBool('notification_permission_asked_v1', true);
      if (accepted != true) return;
      final result = await messaging.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
        sound: true,
      );
      if (kDebugMode) {
        debugPrint('FCM authorization: ${result.authorizationStatus}');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('FCM permission unavailable.');
    }
  }

  /// Renders a non-intrusive floating toast notification when push arrives while app is in active use.
  static void _showForegroundNotification(RemoteMessage message) {
    final title =
        message.notification?.title ??
        message.data['title'] ??
        '${AppConstants.companyName} Dispatch Alert';
    final body =
        message.notification?.body ??
        message.data['body'] ??
        'New update received for your route.';

    Get.snackbar(
      title,
      body,
      snackPosition: SnackPosition.TOP,
      backgroundColor: AppColors.primary,
      colorText: Colors.white,
      icon: const Icon(
        Icons.notifications_active_rounded,
        color: Colors.white,
        size: 28,
      ),
      margin: const EdgeInsets.all(12),
      borderRadius: 16,
      duration: const Duration(seconds: 5),
      isDismissible: true,
      forwardAnimationCurve: Curves.easeOutBack,
      boxShadows: [
        BoxShadow(
          color: AppColors.primary.withValues(alpha: 0.4),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  /// Transmits the driver's active FCM device token to Cheetah backend endpoint `update_fcm_token.php`.
  /// Allows backend event listeners (new order assignment, priority route reordering) to send targeted push messages.
  static void _refreshManifest() {
    if (Get.isRegistered<AuthController>()) {
      Get.find<AuthController>().refreshRoleData();
    }
  }

  /// Deletes the device FCM token on logout so the next rider on this
  /// phone never receives the previous rider's assignment pushes. The
  /// server also clears its stored token in logout.php.
  static Future<void> onLogout() async {
    // Block re-registration synchronously, before any await, so a
    // token-refresh event during logout cannot re-register this
    // device for the signed-out rider (audit M-15).
    _signedOut = true;
    _generation++;
    fcmToken = null;
    if (!isAvailable) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
  }

  static Future<void> syncTokenWithBackend([String? explicitApiToken]) async {
    if (!isAvailable || !_isSignedIn) return;
    final generation = _generation;
    final token =
        explicitApiToken ?? Get.find<AuthController>().userToken.value;
    bool active() =>
        generation == _generation &&
        _isSignedIn &&
        Get.find<AuthController>().userToken.value == token;
    try {
      final messaging = FirebaseMessaging.instance;
      final ready = await registrationAllowed(
        active: active,
        permission: () async {
          final status =
              (await messaging.getNotificationSettings()).authorizationStatus;
          return status == AuthorizationStatus.authorized ||
              status == AuthorizationStatus.provisional;
        },
        appleToken: defaultTargetPlatform == TargetPlatform.iOS
            ? messaging.getAPNSToken
            : null,
      );
      if (!ready || !active()) return;
      final device = fcmToken ?? await messaging.getToken();
      if (device == null || device.isEmpty || !active()) return;
      if (fcmToken != null && fcmToken != device) return;
      fcmToken = device;

      final url = Uri.parse('${AppConstants.apiUrl}update_fcm_token.php');
      final response = await http
          .post(
            url,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/x-www-form-urlencoded',
            },
            // Bearer header only — the API token must not also travel in
            // the form body where server logs could capture it.
            body: {'fcm_token': device},
          )
          .timeout(const Duration(seconds: 10));

      if (kDebugMode && response.statusCode != 200) {
        debugPrint('FCM token sync HTTP ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('FCM registration unavailable.');
    }
  }
}
