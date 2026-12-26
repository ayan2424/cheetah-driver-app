import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/session_store.dart';
import '../services/firebase_service.dart';
import '../services/offline_sync_service.dart';
import 'parcel_controller.dart';
import 'picking_controller.dart';
import 'wallet_controller.dart';
import '../utils/constants.dart';
import '../utils/app_translations.dart';

/// [AuthController] manages authentication state, user identity observables, theme preferences,
/// localized language settings, and active session lifecycles across the mobile application.
///
/// Core Responsibilities:
/// 1. Session Hydration: Reads hardware-isolated bearer tokens on boot and fetches refreshed profile metadata.
/// 2. Role-Based Navigation: Evaluates `userRole` ('driver' vs 'picker') to dynamically configure UI tabs.
/// 3. Device Lifecycle Monitoring: Implements [WidgetsBindingObserver] to verify GPS guard enforcement
///    and platform brightness shifts whenever the application resumes from background state.
/// 4. Zero-Leak Logout & Invalidation: Safely tears down live GPS telemetry timers, clears Keystore/Keychain
///    tokens, and flushes cached preferences upon sign-out or 401 unauthorized triggers.
/// 5. Network Awareness: Monitors real-time internet connectivity status to display offline HUD banners.
class AuthController extends GetxController with WidgetsBindingObserver {
  var isLoading = false.obs;
  var userToken = ''.obs;
  var userName = ''.obs;
  var userEmail = ''.obs;
  var userPhone = ''.obs;
  var userRole = 'driver'.obs; // 'driver' or 'picker'
  var userAvatarUrl = ''.obs;
  var branchName = ''.obs;
  var branchCity = ''.obs;
  var isDarkMode = true.obs;
  var themePreference = 'system'.obs; // 'system', 'dark', 'light'
  var selectedLanguage =
      'en'.obs; // 'en', 'sw', 'ur', 'ar', 'fr', 'es', 'de', 'tr', 'zh'
  RxString get appLanguage => selectedLanguage;

  // Real-time network state observables
  var isOffline = false.obs;
  var showReconnectedBanner = false.obs;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _refreshTimer;

  /// Stale-response guard for profile fetches (audit C-6) and
  /// re-entrancy guards for logout/session-expiry (M-15/M-16).
  int _profileFetchSequence = 0;
  bool _isLoggingOut = false;
  bool _handlingSessionExpiry = false;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    // Offline queue sync must work for memory-only sessions too
    // (secure storage failed at login): give it the live session
    // instead of only SessionStore (audit M-3).
    OfflineSyncService.sessionProvider = () =>
        (token: userToken.value, email: userEmail.value);
    _initConnectivityWatcher();
    loadUserSession();
    // Assignment safety net: FCM is optional in white-label builds and
    // several server assignment paths send no push, so poll the
    // manifest/tasks every 90s while signed in.
    _refreshTimer = Timer.periodic(const Duration(seconds: 90), (_) {
      if (userToken.value.isNotEmpty) refreshRoleData();
    });
  }

  void _initConnectivityWatcher() async {
    final initial = await Connectivity().checkConnectivity();
    isOffline.value = _hasNoConnection(initial);

    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final none = _hasNoConnection(results);
      if (none) {
        isOffline.value = true;
        showReconnectedBanner.value = false;
      } else {
        if (isOffline.value) {
          isOffline.value = false;
          showReconnectedBanner.value = true;
          Future.delayed(const Duration(seconds: 4), () {
            showReconnectedBanner.value = false;
          });
        }
      }
    });
  }

  /// Offline only when every interface is `none` (ethernet/VPN count as
  /// online, not just mobile/wifi).
  static bool _hasNoConnection(List<ConnectivityResult> results) =>
      results.isEmpty || results.every((r) => r == ConnectivityResult.none);

  @override
  void onClose() {
    _refreshTimer?.cancel();
    _connectivitySub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    if (themePreference.value == 'system') {
      _applyThemePreference('system');
    }
  }

  /// Triggered whenever courier returns to the app from OS home screen or third-party navigation app.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      // Re-verify GPS only while a delivery is actively sharing location;
      // idle riders and pickers must never see a location dialog.
      if (LocationService.isSharingActive) {
        LocationService.checkAndEnforceLocationState();
      }
      if (userToken.value.isNotEmpty) refreshRoleData();
      if (themePreference.value == 'system') {
        _applyThemePreference('system');
      }
    }
  }

  /// Refreshes whichever role data is registered (parcels/wallet for
  /// drivers, pick tasks for pickers). Used by polling, app resume,
  /// FCM and the app-bar refresh button.
  void refreshRoleData() {
    // Safety net for the offline queue (Astra H11): the retry timer
    // is the primary wake-up, but polling/resume/FCM/manual refresh
    // also re-check due items in case the timer was lost while the
    // app was backgrounded. Backoff/failed items are skipped inside
    // the sync pass, so this cannot hot-loop.
    if (userToken.value.isNotEmpty) {
      OfflineSyncService.syncPendingPods();
    }
    if (userRole.value == 'picker') {
      if (Get.isRegistered<PickingController>()) {
        Get.find<PickingController>().fetchTasks();
      }
      return;
    }
    if (Get.isRegistered<ParcelController>()) {
      Get.find<ParcelController>().fetchParcels();
    }
    if (Get.isRegistered<WalletController>()) {
      Get.find<WalletController>().fetchWallet();
    }
  }

  /// Wipes the previous rider's in-memory data so a shared phone never
  /// shows their parcels, receiver details, COD cash or wallet to the
  /// next rider (especially offline, where fresh fetch may fail).
  void clearRoleData() {
    if (Get.isRegistered<ParcelController>()) {
      final c = Get.find<ParcelController>();
      c.parcelsList.clear();
      c.filteredParcels.clear();
      c.searchQuery.value = '';
      c.activeFilter.value = 'all';
      c.searchController.clear();
      c.stats.value = c.stats.value.copyWithZero();
    }
    if (Get.isRegistered<WalletController>()) {
      final w = Get.find<WalletController>();
      w.invalidatePendingFetch();
      w.pendingBalance.value = 0;
      w.totalEarned.value = 0;
      w.totalPaid.value = 0;
      w.history.clear();
      w.loadError.value = '';
      w.commissionRate.value = null;
      w.currencyCode.value = '';
    }
    if (Get.isRegistered<PickingController>()) {
      final t = Get.find<PickingController>();
      t.invalidatePendingFetch();
      t.tasks.clear();
      t.loadError.value = '';
    }
    branchName.value = '';
    branchCity.value = '';
  }

  /// Hydrates the reactive session from secure storage and cached preferences on cold start.
  /// Never throws: a storage failure leaves the rider signed out on the
  /// login screen instead of bricking startup.
  Future<void> loadUserSession() async {
    try {
      await _loadUserSession();
    } catch (_) {
      userToken.value = '';
    }
  }

  Future<void> _loadUserSession() async {
    final prefs = await SharedPreferences.getInstance();
    userToken.value = await SessionStore.readToken();
    userName.value = prefs.getString('user_name') ?? 'Rider';
    userEmail.value = prefs.getString('user_email') ?? '';
    userPhone.value = prefs.getString('user_phone') ?? '';
    userRole.value = prefs.getString('user_role') ?? 'driver';
    userAvatarUrl.value = prefs.getString('user_avatar') ?? '';
    branchName.value = prefs.getString('branch_name') ?? 'Main Hub';
    branchCity.value = prefs.getString('branch_city') ?? 'Headquarters';

    final savedLang = prefs.getString('selected_language');
    if (savedLang != null && savedLang.isNotEmpty) {
      selectedLanguage.value = AppTranslations.resolveLanguageCode(savedLang);
    } else {
      // Auto-detect mobile device operating system locale on first cold boot
      final deviceLocale = WidgetsBinding
          .instance
          .platformDispatcher
          .locale
          .languageCode
          .toLowerCase();
      final resolved = AppTranslations.resolveLanguageCode(deviceLocale);
      if (AppTranslations.supportedLanguageCodes.contains(resolved)) {
        selectedLanguage.value = resolved;
      } else {
        selectedLanguage.value = 'en';
      }
    }
    themePreference.value = prefs.getString('theme_preference') ?? 'system';
    _applyThemePreference(themePreference.value);

    // If an authenticated session exists, refresh profile and push sync.
    // Location sharing is NOT started here: it begins only when the
    // manifest shows a parcel Out for Delivery (see ParcelController).
    if (userToken.value.isNotEmpty) {
      fetchUserProfile();
      // Restored session: register the token, but do not ask for
      // notification permission on cold start — that ask happens
      // once, with an explanation, right after manual login.
      FirebaseService.syncTokenWithBackend(userToken.value);
      OfflineSyncService.syncPendingPods();
    }
  }

  /// Updates theme mode setting ('system', 'dark', 'light') and persists selection.
  Future<void> setThemePreference(String mode) async {
    themePreference.value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme_preference', mode);
    _applyThemePreference(mode);
  }

  /// Evaluates whether dark styling should be applied based on user preference or OS system theme.
  bool isDark(BuildContext context) {
    final pref = themePreference.value;
    if (pref == 'dark') return true;
    if (pref == 'light') return false;
    return MediaQuery.of(context).platformBrightness == Brightness.dark;
  }

  void _applyThemePreference(String mode) {
    if (mode == 'dark') {
      isDarkMode.value = true;
    } else if (mode == 'light') {
      isDarkMode.value = false;
    } else {
      // System mode: Query actual mobile device platform brightness
      final brightness =
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
      isDarkMode.value = (brightness == Brightness.dark);
    }
  }

  /// Synchronizes latest courier profile, branch assignment, and avatar from server.
  Future<void> fetchUserProfile() async {
    final token = userToken.value;
    if (token.isEmpty) return;
    final sequence = ++_profileFetchSequence;
    final res = await ApiService.fetchProfile(token);
    // A slow profile response for a previous rider must never
    // overwrite (or persist) over the current rider (audit C-6),
    // and its 401 must not log the new rider out.
    if (sequence != _profileFetchSequence || token != userToken.value) {
      return;
    }
    if (res['http_status'] == 401) {
      await handleSessionExpired();
      return;
    }
    if (res['success'] == true && res['user'] is Map) {
      final u = Map<String, dynamic>.from(res['user'] as Map);
      userName.value = u['name']?.toString() ?? userName.value;
      userEmail.value = u['email']?.toString() ?? userEmail.value;
      userPhone.value = u['phone']?.toString() ?? '';
      userAvatarUrl.value = u['profile_image']?.toString() ?? '';
      final role = u['role']?.toString();
      if (role == 'driver' || role == 'picker') {
        userRole.value = role!;
      }

      if (u['branch'] is Map) {
        final branch = Map<String, dynamic>.from(u['branch'] as Map);
        branchName.value = branch['name']?.toString() ?? branchName.value;
        branchCity.value = branch['city']?.toString() ?? branchCity.value;
      }

      if (token != userToken.value) return;
      final prefs = await SharedPreferences.getInstance();
      if (token != userToken.value) return;
      await prefs.setString('user_name', userName.value);
      await prefs.setString('user_email', userEmail.value);
      await prefs.setString('user_phone', userPhone.value);
      await prefs.setString('user_avatar', userAvatarUrl.value);
      await prefs.setString('branch_name', branchName.value);
      await prefs.setString('branch_city', branchCity.value);
      await prefs.setString('user_role', userRole.value);
    }
  }

  /// Updates active localization language and saves to persistent preferences.
  Future<void> setAppLanguage(String langCode) async {
    selectedLanguage.value = langCode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('selected_language', langCode);
  }

  /// Toggles between light and dark theme modes.
  Future<void> toggleTheme() async {
    final nextMode = isDarkMode.value ? 'light' : 'dark';
    await setThemePreference(nextMode);
  }

  /// Performs secure courier or picker login against the Cheetah REST API.
  ///
  /// Flow:
  /// 1. Transmits credentials via POST to `api/v1/driver/login.php`.
  /// 2. Stores token in hardware Keystore/Keychain via [SessionStore].
  /// 3. Sets reactive role ('driver' vs 'picker') for layout rendering.
  /// 4. Boots background GPS tracking and syncs FCM notification token.
  /// 5. Transitions to [AppRoutes.HOME].
  Future<void> login(String email, String password) async {
    if (email.isEmpty || password.isEmpty) {
      Get.snackbar(
        'Error',
        'Please fill in all fields',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      Get.snackbar(
        'Error',
        'Please enter a valid email address',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    final configError = AppConstants.serverConfigError;
    if (configError != null) {
      Get.snackbar(
        'Server not configured',
        configError,
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 6),
      );
      return;
    }

    isLoading.value = true;
    try {
      final res = await ApiService.login(email, password);

      final user = res['user'] is Map
          ? Map<String, dynamic>.from(res['user'] as Map)
          : const <String, dynamic>{};
      final token = (res['token'] ?? res['api_token'] ?? '').toString();
      final role = (user['role'] ?? '').toString();
      if (res['success'] == true &&
          token.isNotEmpty &&
          (role == 'driver' || role == 'picker')) {
        final name = user['name']?.toString() ?? 'Rider';
        final userEmailVal = user['email']?.toString() ?? email;

        // Secure storage can fail (e.g. unsigned iOS simulator build
        // without Keychain entitlement). That must never kill login
        // silently: keep the session in memory only — never downgrade
        // the token to plaintext — and warn the rider below.
        final persisted = await SessionStore.writeToken(token);
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('user_name', name);
          await prefs.setString('user_email', userEmailVal);
          await prefs.setString('user_role', role);
        } catch (_) {
          // Cached profile fields are a convenience only; the live
          // session below does not depend on them.
        }

        userToken.value = token;
        userName.value = name;
        userEmail.value = userEmailVal;
        userRole.value = role;

        clearRoleData();
        fetchUserProfile();
        // Location sharing starts from the manifest, only while a parcel
        // is Out for Delivery — never unconditionally at login.
        // Queued PODs from this rider's earlier session sync now, even
        // though no connectivity-change event will fire.
        OfflineSyncService.syncPendingPods();

        Get.offAllNamed(AppRoutes.HOME);
        // Notification permission is asked only now — after login,
        // with an explanation — never before the login screen.
        unawaited(FirebaseService.onLogin(token));
        Get.snackbar(
          'Success',
          persisted
              ? 'Welcome back, $name!'
              : 'Welcome back, $name! Your session could not be saved '
                    'securely on this device, so you will need to sign '
                    'in again after closing the app.',
          snackPosition: SnackPosition.BOTTOM,
          duration: Duration(seconds: persisted ? 3 : 6),
        );
      } else {
        Get.snackbar(
          'Login Failed',
          res['success'] == true
              ? 'This account cannot use the driver app. '
                    'Please use a driver or picker account.'
              : (res['error'] ?? 'Invalid credentials'),
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (_) {
      // No login step may fail silently — the rider always gets a
      // clear message instead of a dead Sign In button.
      Get.snackbar(
        'Login Failed',
        'Something went wrong while signing in. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  /// Initiates password reset dispatch flow for forgotten courier credentials.
  Future<void> requestPasswordReset(String email) async {
    final configError = AppConstants.serverConfigError;
    if (configError != null) {
      Get.snackbar(
        'Server not configured',
        configError,
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 6),
      );
      return;
    }
    if (email.isEmpty ||
        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      Get.snackbar(
        'Error',
        'Please enter a valid email address',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
      return;
    }

    isLoading.value = true;
    final res = await ApiService.forgotPassword(email);
    isLoading.value = false;

    if (res['success'] == true) {
      Get.snackbar(
        'Email Sent',
        res['message']?.toString() ??
            'If an account exists for this email, a reset link has '
                'been sent.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
      );
    } else {
      Get.snackbar(
        'Error',
        res['message']?.toString() ??
            res['error']?.toString() ??
            'Could not send the reset email. Please try again.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
    }
  }

  /// Terminates active session, shuts down background telemetry, revokes server token, and flushes local credentials.
  Future<void> logout() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    try {
      // Block FCM re-registration FIRST, synchronously, so a token
      // refresh during the awaits below cannot re-register this
      // device for the signed-out rider (audit M-15).
      try {
        await FirebaseService.onLogout();
      } catch (_) {}
      try {
        await LocationService.stopLiveLocationTracking();
      } catch (_) {}
      final token = userToken.value;
      if (token.isNotEmpty) {
        try {
          // Server revokes the API token and clears the FCM token so
          // this device stops receiving the previous rider's pushes.
          await ApiService.logout(token);
        } catch (_) {}
      }
      await _clearSessionPrefs();
      Get.offAllNamed(AppRoutes.LOGIN);
    } finally {
      _isLoggingOut = false;
    }
  }

  /// Removes only session identity. Language/theme preferences and any
  /// queued offline POD evidence (owned by the previous rider, guarded
  /// in OfflineSyncService) survive logout.
  Future<void> _clearSessionPrefs() async {
    clearRoleData();
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final key in [
        'user_name',
        'user_email',
        'user_phone',
        'user_role',
        'user_avatar',
        'branch_name',
        'branch_city',
      ]) {
        await prefs.remove(key);
      }
    } catch (_) {
      // In-memory identity below is cleared regardless, so logout
      // always finishes even if local storage is unreachable.
    }
    await SessionStore.clearToken();
    userToken.value = '';
    userName.value = '';
    userEmail.value = '';
    userPhone.value = '';
    userRole.value = 'driver';
    userAvatarUrl.value = '';
  }

  /// Automatically triggered upon receiving HTTP 401 Unauthorized from backend.
  /// Protects against stale session data or account revocation on the web portal.
  Future<void> handleSessionExpired() async {
    if (userToken.value.isEmpty || _handlingSessionExpiry) return;
    _handlingSessionExpiry = true;
    try {
      await FirebaseService.onLogout();
    } catch (_) {}
    await LocationService.stopLiveLocationTracking();
    await _clearSessionPrefs();
    _handlingSessionExpiry = false;
    Get.offAllNamed(AppRoutes.LOGIN);
    Get.snackbar(
      'Session Expired ⚠️',
      'Your session has expired or was logged in on another device. Please log in again.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.redAccent,
      colorText: Colors.white,
      duration: const Duration(seconds: 5),
    );
  }

  /// Uploads custom camera photo or assigns a pre-rendered 3D courier avatar.
  Future<bool> updateAvatar({File? avatarFile, String? presetAvatar}) async {
    final token = userToken.value;
    if (token.isEmpty) return false;
    isLoading.value = true;
    final res = await ApiService.updateProfile(
      token: token,
      avatarFile: avatarFile,
      presetAvatar: presetAvatar,
    );
    isLoading.value = false;
    if (token != userToken.value) return false;

    if (res['http_status'] == 401) {
      await handleSessionExpired();
      return false;
    }
    if (res['success'] == true && res['user'] is Map) {
      final profileImage = (res['user'] as Map)['profile_image'];
      if (profileImage != null) {
        userAvatarUrl.value = profileImage.toString();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('user_avatar', userAvatarUrl.value);
      }
      Get.snackbar(
        'Profile Updated',
        'Your profile picture has been synced with the website!',
        snackPosition: SnackPosition.BOTTOM,
      );
      return true;
    } else {
      Get.snackbar(
        'Update Failed',
        res['error'] ?? 'Could not update profile',
        snackPosition: SnackPosition.BOTTOM,
      );
      return false;
    }
  }

  /// Updates display name / phone via update_profile.php.
  Future<bool> updateNamePhone(String name, String phone) async {
    final token = userToken.value;
    if (token.isEmpty) return false;
    isLoading.value = true;
    final res = await ApiService.updateProfile(
      token: token,
      name: name.trim(),
      phone: phone.trim(),
    );
    isLoading.value = false;
    if (token != userToken.value) return false;
    if (res['http_status'] == 401) {
      await handleSessionExpired();
      return false;
    }
    if (res['success'] == true) {
      userName.value = name.trim();
      userPhone.value = phone.trim();
      if (token != userToken.value) return false;
      final prefs = await SharedPreferences.getInstance();
      if (token != userToken.value) return false;
      await prefs.setString('user_name', userName.value);
      await prefs.setString('user_phone', userPhone.value);
      Get.snackbar(
        'Profile Updated',
        'Your details have been saved.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return true;
    }
    Get.snackbar(
      'Update Failed',
      res['error'] ?? 'Could not update profile',
      snackPosition: SnackPosition.BOTTOM,
    );
    return false;
  }

  /// Validates existing password and applies newly entered credential.
  Future<bool> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final token = userToken.value;
    if (token.isEmpty) return false;
    isLoading.value = true;
    final res = await ApiService.changePassword(
      token: token,
      currentPassword: currentPassword,
      newPassword: newPassword,
    );
    isLoading.value = false;
    // Session changed mid-request: never apply token rotation or a
    // 401 logout to a different rider's session.
    if (token != userToken.value) return false;

    if (res['success'] == true) {
      // The server rotates the API token on password change and kills
      // the old one immediately — persist the new token or the very
      // next request would look like a session expiry.
      final newToken = (res['token'] ?? res['api_token'] ?? '').toString();
      if (newToken.isNotEmpty) {
        userToken.value = newToken;
        // If secure storage is unavailable the new token lives in
        // memory only; the rider signs in again after closing the app
        // instead of the change failing silently.
        await SessionStore.writeToken(newToken);
        // Live location must not keep sending the dead old token —
        // its 401 would log the rider out mid-delivery.
        LocationService.updateToken(newToken);
      }
      Get.snackbar(
        'Success',
        'Password updated successfully!',
        snackPosition: SnackPosition.BOTTOM,
      );
      return true;
    } else if (res['http_status'] == 401) {
      await handleSessionExpired();
      return false;
    } else {
      Get.snackbar(
        'Error',
        res['error'] ?? 'Could not update password',
        snackPosition: SnackPosition.BOTTOM,
      );
      return false;
    }
  }
}
