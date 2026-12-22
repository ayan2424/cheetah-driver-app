import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../controllers/parcel_controller.dart';
import '../utils/constants.dart';
import 'session_store.dart';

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
///   the initialization failure and runs 100% functionally in Standalone Mode without crashing.
/// - When Firebase is configured, it registers background handlers, requests Android 13+ / iOS
///   notification permissions, listens to token rotation, and syncs device tokens to `update_fcm_token.php`.
class FirebaseService {
  static bool isAvailable = false;
  static String? fcmToken;

  /// Initializes Firebase Core & FCM with crash-safe fallback to Standalone Mode.
  static Future<void> init() async {
    try {
      await Firebase.initializeApp();
      isAvailable = true;

      // Register background handler
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

      // Setup FCM permissions and message listeners
      await _setupFcm();
    } catch (e) {
      isAvailable = false;
      if (kDebugMode) {
        debugPrint('Firebase optional mode: standalone ($e)');
      }
    }
  }

  /// Configures FCM runtime notification permissions, device registration tokens, and foreground alert banners.
  static Future<void> _setupFcm() async {
    if (!isAvailable) return;

    try {
      final messaging = FirebaseMessaging.instance;

      // 1. Request Notification Permissions (Android 13+ POST_NOTIFICATIONS & iOS APNs)
      final settings = await messaging.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
        sound: true,
      );

      if (kDebugMode) {
        debugPrint('FCM authorization: ${settings.authorizationStatus}');
      }

      // 2. Fetch unique device registration token (never logged)
      fcmToken = await messaging.getToken();

      // 3. Foreground Message Listener (Displays in-app floating banner when dispatch alerts arrive)
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        _showForegroundNotification(message);
        _refreshManifest();
      });

      // 4. Token Refresh Listener: Automatically updates server when Google FCM rotates the token
      messaging.onTokenRefresh.listen((newToken) {
        fcmToken = newToken;
        syncTokenWithBackend();
      });

      // 5. Message opened from the OS notification bar, or the push
      // that cold-started the app: refresh the manifest so the new
      // assignment is visible immediately.
      FirebaseMessaging.onMessageOpenedApp.listen((_) => _refreshManifest());
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _refreshManifest();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('FCM setup warning: $e');
    }
  }

  /// Renders a non-intrusive floating toast notification when push arrives while app is in active use.
  static void _showForegroundNotification(RemoteMessage message) {
    final title =
        message.notification?.title ??
        message.data['title'] ??
        '${AppConstants.companyName} Dispatch Alert';
    final body = message.notification?.body ?? message.data['body'] ?? 'New update received for your route.';

    Get.snackbar(
      title,
      body,
      snackPosition: SnackPosition.TOP,
      backgroundColor: AppColors.primary,
      colorText: Colors.white,
      icon: const Icon(Icons.notifications_active_rounded, color: Colors.white, size: 28),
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
    if (Get.isRegistered<ParcelController>()) {
      Get.find<ParcelController>().fetchParcels();
    }
  }

  /// Deletes the device FCM token on logout so the next rider on this
  /// phone never receives the previous rider's assignment pushes. The
  /// server also clears its stored token in logout.php.
  static Future<void> onLogout() async {
    if (!isAvailable) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    fcmToken = null;
  }

  static Future<void> syncTokenWithBackend([String? explicitApiToken]) async {
    if (!isAvailable) return;
    if (fcmToken == null || fcmToken!.isEmpty) {
      // Token may not have been ready at startup; try once more now
      // instead of silently never registering for push.
      try {
        fcmToken = await FirebaseMessaging.instance.getToken();
      } catch (_) {}
      if (fcmToken == null || fcmToken!.isEmpty) return;
    }

    try {
      final token = explicitApiToken ?? await SessionStore.readToken();
      if (token.isEmpty) return;

      final url = Uri.parse('${AppConstants.apiUrl}update_fcm_token.php');
      final response = await http.post(
        url,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        // Bearer header only — the API token must not also travel in
        // the form body where server logs could capture it.
        body: {'fcm_token': fcmToken!},
      ).timeout(const Duration(seconds: 10));

      if (kDebugMode && response.statusCode != 200) {
        debugPrint('FCM token sync HTTP ${response.statusCode}');
      }
    } catch (e) {
      if (kDebugMode) debugPrint('FCM token sync error: $e');
    }
  }
}
