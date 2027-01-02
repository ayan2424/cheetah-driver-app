import '../utils/driver_safety.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:signature/signature.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shimmer/shimmer.dart';

import '../controllers/auth_controller.dart';
import '../controllers/parcel_controller.dart';
import '../controllers/wallet_controller.dart';
import '../models/parcel_model.dart';
import '../services/offline_sync_service.dart';
import '../services/location_service.dart';
import '../utils/constants.dart';
import '../utils/money_format.dart';
import '../utils/shift_summary.dart';
import '../utils/app_translations.dart';
import '../utils/device_access.dart';
import 'home/qr_scanner_view.dart';
import 'home/tabs/picking_tab.dart';

class HomeView extends StatelessWidget {
  // AuthController is registered once in main.dart and owns the active token,
  // theme, and session. Reusing it keeps delivery and cash-log refreshes in
  // the same authenticated state.
  final AuthController authController = Get.find<AuthController>();
  final ParcelController parcelController = Get.put(ParcelController());
  final WalletController walletController = Get.put(WalletController());
  final RxInt selectedNavIndex = 0.obs;
  final RxBool _qrScanHandled = false.obs;

  HomeView({super.key});

  Future<XFile?> _pickPhoto(
    BuildContext context,
    ImagePicker picker,
    ImageSource source, {
    required double size,
    int? quality,
  }) {
    final session = authController.userToken.value;
    return selectDevicePhoto<XFile>(
      active: () =>
          context.mounted &&
          session.isNotEmpty &&
          session == authController.userToken.value,
      select: () => picker.pickImage(
        source: source,
        imageQuality: quality,
        maxWidth: size,
        maxHeight: size,
      ),
      onFailure: () => Get.snackbar(
        t(source == ImageSource.camera ? 'Camera' : 'Gallery'),
        t('Check photo permissions in device settings and try again.'),
        snackPosition: SnackPosition.BOTTOM,
      ),
    );
  }

  /// Single source of truth for selectable languages (C-4): only
  /// languages that actually have a translation map in
  /// app_translations.dart. Profile label and selector both read
  /// this list so they can never drift apart.
  static const List<Map<String, String>> supportedLanguages = [
    {'code': 'en', 'name': 'English', 'region': 'Global Default 🌐'},
    {'code': 'ur', 'name': 'اردو', 'region': 'Pakistan 🇵🇰'},
    {'code': 'ar', 'name': 'العربية', 'region': 'Saudi Arabia 🇸🇦'},
    {'code': 'de', 'name': 'Deutsch', 'region': 'Germany 🇩🇪'},
    {'code': 'es', 'name': 'Español', 'region': 'Spain 🇪🇸'},
    {'code': 'es-ar', 'name': 'Español', 'region': 'Argentina 🇦🇷'},
    {'code': 'es-co', 'name': 'Español', 'region': 'Colombia 🇨🇴'},
    {'code': 'es-do', 'name': 'Español', 'region': 'Dominican Republic 🇩🇴'},
    {'code': 'fr', 'name': 'Français', 'region': 'France 🇫🇷'},
    {'code': 'hi', 'name': 'हिन्दी', 'region': 'India 🇮🇳'},
    {'code': 'id', 'name': 'Bahasa Indonesia', 'region': 'Indonesia 🇮🇩'},
    {'code': 'ja-jp', 'name': '日本語', 'region': 'Japan 🇯🇵'},
    {'code': 'ko-kr', 'name': '한국어', 'region': 'South Korea 🇰🇷'},
    {'code': 'nl-nl', 'name': 'Nederlands', 'region': 'Netherlands 🇳🇱'},
    {'code': 'pt-br', 'name': 'Português', 'region': 'Brazil 🇧🇷'},
    {'code': 'pt-pt', 'name': 'Português', 'region': 'Portugal 🇵🇹'},
    {'code': 'ro-ro', 'name': 'Română', 'region': 'Romania 🇷🇴'},
    {'code': 'ru', 'name': 'Русский', 'region': 'Russia 🇷🇺'},
    {'code': 'sw', 'name': 'Kiswahili', 'region': 'East Africa 🌍'},
    {'code': 'tr', 'name': 'Türkçe', 'region': 'Turkey 🇹🇷'},
    {'code': 'vi-vn', 'name': 'Tiếng Việt', 'region': 'Vietnam 🇻🇳'},
    {'code': 'zh', 'name': '中文 (簡)', 'region': 'China 🇨🇳'},
    {'code': 'zh-tw', 'name': '中文 (繁)', 'region': 'Taiwan 🇹🇼'},
  ];

  /// True only when [code] has a real translation map: a probe string
  /// that differs from English in every supported language must come
  /// back translated. Guards the "Language Updated" message so it is
  /// never shown for a language that did not actually apply (C-4).
  static bool languageActuallyApplies(String code) {
    if (code == 'en') return true;
    return AppTranslations.get('Sign Out', code) != 'Sign Out';
  }

  String t(String text) => text.localize(authController.selectedLanguage.value);

  String get _currencyCode {
    // System currency from wallet API first; parcel currency next;
    // USD only as last-resort label for old servers.
    if (walletController.currencyCode.value.isNotEmpty) {
      return walletController.currencyCode.value;
    }
    if (parcelController.parcelsList.isNotEmpty &&
        parcelController.parcelsList.first.currencyCode.isNotEmpty) {
      return parcelController.parcelsList.first.currencyCode;
    }
    return 'USD';
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final isDark = authController.isDark(context);
      final bgColor = isDark ? AppColors.background : AppColorsLight.background;
      final cardColor = isDark ? AppColors.cardBg : AppColorsLight.cardBg;
      final borderColor = isDark
          ? AppColors.cardBorder
          : AppColorsLight.cardBorder;
      final textColor = isDark ? Colors.white : AppColorsLight.textMain;
      final subtextColor = isDark
          ? const Color(0xFFd4d4d8)
          : AppColorsLight.textMuted;
      final logoAsset = isDark
          ? 'assets/images/whiteLogo.png'
          : 'assets/images/logo.png';

      return Scaffold(
        extendBody: false,
        backgroundColor: bgColor,
        appBar: AppBar(
          backgroundColor: cardColor,
          elevation: 0,
          title: Row(
            children: [
              // Dynamic Logo (whiteLogo in Dark Mode, logo in Light Mode)
              Image.asset(
                logoAsset,
                height: 32,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.delivery_dining,
                    size: 20,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            // Theme Toggle Button
            IconButton(
              icon: Icon(
                isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                color: isDark ? Colors.amberAccent : AppColors.primary,
              ),
              onPressed: () => authController.toggleTheme(),
            ),
            IconButton(
              icon: Icon(Icons.refresh, color: subtextColor),
              onPressed: () {
                authController.refreshRoleData();
                Get.snackbar(
                  'Refreshing',
                  authController.userRole.value == 'picker'
                      ? 'Fetching latest pick tasks...'
                      : 'Fetching latest parcels...',
                  snackPosition: SnackPosition.BOTTOM,
                  duration: const Duration(seconds: 1),
                );
              },
            ),
            IconButton(
              icon: const Icon(Icons.logout, color: Colors.redAccent),
              onPressed: () => _confirmLogout(context, isDark),
            ),
          ],
        ),
        body:
            parcelController.isLoading.value &&
                parcelController.parcelsList.isEmpty &&
                authController.userRole.value != 'picker'
            ? _buildShimmerLoadingList(isDark, cardColor, borderColor)
            : Column(
                children: [
                  // Real-Time Live Network State HUD Banner
                  _buildNetworkStatusHud(context, isDark),
                  // Reactive Offline Queue Sync Banner
                  ValueListenableBuilder<int>(
                    valueListenable: OfflineSyncService.queueChanges,
                    builder: (context, _, _) {
                      // Owner filter (C-2): only the signed-in rider's
                      // queued items are counted, their errors shown,
                      // and only they can be discarded. The service
                      // applies the same email match as its sync guard
                      // and re-checks ownership inside discardItem.
                      // POD entries only: queued warehouse picks have
                      // their own banner/count in the Picking tab, so
                      // they must not inflate the deliveries banner.
                      final items = OfflineSyncService.queuedItems(
                        ownerEmail: authController.userEmail.value,
                        type: 'pod',
                      );
                      final count = items.length;
                      final unavailableReason =
                          OfflineSyncService.queueUnavailableReason;
                      QueuedPodItem? failedItem;
                      for (final item in items) {
                        if (item.syncAttempts > 0 &&
                            item.lastSyncError != null) {
                          failedItem = item;
                          break;
                        }
                      }

                      Widget? banner;
                      if (failedItem != null) {
                        final failed = failedItem;
                        banner = Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          color: Colors.redAccent.withValues(alpha: 0.18),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                size: 18,
                                color: Colors.redAccent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  failed.lastSyncError!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.redAccent,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    OfflineSyncService.retryFailedItems(),
                                child: Text(
                                  t('Retry'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () async {
                                  final confirmed = await Get.dialog<bool>(
                                    AlertDialog(
                                      title: const Text(
                                        'Discard queued delivery?',
                                      ),
                                      content: const Text(
                                        'This delivery proof will be '
                                        'deleted from the device and never '
                                        'sent to the server. Only discard '
                                        'if dispatch told you to.',
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Get.back(result: false),
                                          child: const Text('Keep'),
                                        ),
                                        ElevatedButton(
                                          onPressed: () =>
                                              Get.back(result: true),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: Colors.redAccent,
                                            foregroundColor: Colors.white,
                                          ),
                                          child: const Text('Discard'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirmed == true) {
                                    await OfflineSyncService.discardItem(
                                      failed.key,
                                    );
                                  }
                                },
                                child: Text(
                                  t('Discard'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.redAccent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      } else if (count > 0) {
                        banner = Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          color: AppColors.accentGold.withValues(alpha: 0.18),
                          child: Row(
                            children: [
                              Icon(
                                Icons.cloud_off,
                                size: 18,
                                color: isDark
                                    ? AppColors.accentGold
                                    : const Color(0xFF92400E),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '$count ${t('offline deliveries queued (will auto-sync when online)')}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? AppColors.accentGold
                                        : const Color(0xFF92400E),
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    OfflineSyncService.retryFailedItems(),
                                child: Text(
                                  t('Sync now'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      if (unavailableReason == null && banner == null) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (unavailableReason != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              color: Colors.redAccent.withValues(alpha: 0.18),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.warning_amber_outlined,
                                    size: 18,
                                    color: Colors.redAccent,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      unavailableReason,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.redAccent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ?banner,
                        ],
                      );
                    },
                  ),
                  Expanded(
                    child: IndexedStack(
                      index: selectedNavIndex.value.clamp(
                        0,
                        authController.userRole.value == 'picker' ? 1 : 3,
                      ),
                      children: authController.userRole.value == 'picker'
                          ? [
                              PickingTab(),
                              _buildProfileTab(
                                context,
                                isDark,
                                cardColor,
                                borderColor,
                                textColor,
                                subtextColor,
                              ),
                            ]
                          : [
                              _buildDeliveriesTab(
                                context,
                                isDark,
                                cardColor,
                                borderColor,
                                textColor,
                                subtextColor,
                              ),
                              _buildCodSettlementTab(
                                isDark,
                                cardColor,
                                borderColor,
                                textColor,
                                subtextColor,
                              ),
                              _buildWalletTab(
                                context,
                                isDark,
                                cardColor,
                                borderColor,
                                textColor,
                                subtextColor,
                              ),
                              _buildProfileTab(
                                context,
                                isDark,
                                cardColor,
                                borderColor,
                                textColor,
                                subtextColor,
                              ),
                            ],
                    ),
                  ),
                ],
              ),
        // Dynamic Floating Bottom Navigation Bar
        bottomNavigationBar: Container(
          color: Colors.transparent,
          child: SafeArea(
            child: Container(
              margin: const EdgeInsets.only(
                left: 14,
                right: 14,
                bottom: 10,
                top: 5,
              ),
              height: 64,
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF14141A).withOpacity(0.96)
                    : Colors.white.withOpacity(0.96),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withOpacity(0.15)
                      : Colors.black.withOpacity(0.08),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.6 : 0.08),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: authController.userRole.value == 'picker'
                    ? [
                        _buildNavItem(0, Icons.inventory, t('Picking'), isDark),
                        _buildNavItem(1, Icons.person, t('Profile'), isDark),
                      ]
                    : [
                        _buildNavItem(
                          0,
                          Icons.local_shipping,
                          t('Deliveries'),
                          isDark,
                        ),
                        _buildNavItem(
                          1,
                          Icons.account_balance_wallet,
                          t('COD Log'),
                          isDark,
                        ),
                        _buildNavItem(
                          2,
                          Icons.account_balance,
                          t('Wallet'),
                          isDark,
                        ),
                        _buildNavItem(3, Icons.person, t('Profile'), isDark),
                      ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _buildNavItem(int index, IconData icon, String label, bool isDark) {
    final isSelected = selectedNavIndex.value == index;
    final unselectedColor = isDark
        ? const Color(0xFFd4d4d8)
        : AppColorsLight.textMuted;

    return GestureDetector(
      onTap: () => selectedNavIndex.value = index,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary.withOpacity(0.18)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: isSelected
              ? Border.all(color: AppColors.primary.withOpacity(0.5))
              : null,
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: isSelected ? AppColors.primary : unselectedColor,
            ),
            if (isSelected) ...[
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : AppColorsLight.textMain,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // TAB 0: Deliveries View
  Widget _buildDeliveriesTab(
    BuildContext context,
    bool isDark,
    Color cardColor,
    Color borderColor,
    Color textColor,
    Color subtextColor,
  ) {
    return RefreshIndicator(
      onRefresh: () => parcelController.fetchParcels(),
      color: AppColors.primary,
      child: ListView(
        padding: const EdgeInsets.only(
          left: 16.0,
          right: 16.0,
          top: 16.0,
          bottom: 24.0,
        ),
        children: [
          // Search Input Box with Persistent Controller
          Container(
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor),
            ),
            child: TextField(
              controller: parcelController.searchController,
              onChanged: (val) => parcelController.searchParcels(val),
              style: TextStyle(color: textColor, fontSize: 14),
              decoration: InputDecoration(
                hintText: t('Search by Tracking #, Name, Address...'),
                hintStyle: TextStyle(color: subtextColor, fontSize: 13),
                prefixIcon: const Icon(Icons.search, color: AppColors.primary),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Obx(
                      () => parcelController.searchQuery.value.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                Icons.clear,
                                color: subtextColor,
                                size: 20,
                              ),
                              onPressed: () => parcelController.clearSearch(),
                            )
                          : const SizedBox.shrink(),
                    ),
                    // Built-in QR Scan Icon Button
                    IconButton(
                      icon: const Icon(
                        Icons.qr_code_scanner,
                        color: AppColors.primary,
                        size: 22,
                      ),
                      tooltip: t('Scan Parcel QR Code'),
                      onPressed: () => _openCameraQrScanner(context, isDark),
                    ),
                  ],
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // KPI Stats Grid
          Row(
            children: [
              Expanded(
                child: _buildKpiCard(
                  t('Out for Delivery'),
                  parcelController.stats.value.outForDelivery.toString(),
                  Icons.local_shipping_outlined,
                  isDark ? AppColors.accentGold : const Color(0xFF92400E),
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildKpiCard(
                  parcelController.stats.value.cashWarning == null
                      ? t('COD Pending Cash')
                      : '⚠ ${t('COD Pending Cash')}',
                  formatMoney(
                    parcelController.stats.value.codTotal,
                    parcelController.stats.value.currencyCode ?? _currencyCode,
                  ),
                  Icons.payments_outlined,
                  isDark ? AppColors.accentGreen : const Color(0xFF047857),
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Filter Scroll Pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterPill(
                  t('All Parcels'),
                  'all',
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
                _buildFilterPill(
                  t('Out for Delivery'),
                  'Out for Delivery',
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
                _buildFilterPill(
                  t('In Transit'),
                  'In Transit',
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
                _buildFilterPill(
                  t('Pending Pickup'),
                  'Pending',
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
                _buildFilterPill(
                  t('Picked Up'),
                  'Picked Up',
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
                _buildFilterPill(
                  t('Returned'),
                  'Returned',
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
                _buildFilterPill(
                  t('Delivered'),
                  'Delivered',
                  cardColor,
                  borderColor,
                  subtextColor,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          if (parcelController.totalAssigned.value >
              parcelController.parcelsList.length)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Showing ${parcelController.parcelsList.length} of '
                '${parcelController.totalAssigned.value} assigned parcels '
                '(active first).'
                '${parcelController.hasMore.value ? ' Load more below to see and search the rest.' : ''}',
                style: TextStyle(color: subtextColor, fontSize: 12),
              ),
            ),
          // Parcel List
          if (parcelController.filteredParcels.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(Icons.inbox, size: 52, color: subtextColor),
                  const SizedBox(height: 12),
                  Text(
                    t('No matching parcels found.'),
                    style: TextStyle(color: subtextColor, fontSize: 14),
                  ),
                ],
              ),
            )
          else
            ...parcelController.filteredParcels.map(
              (p) => _buildParcelCard(
                context,
                p,
                isDark,
                cardColor,
                borderColor,
                textColor,
                subtextColor,
              ),
            ),
          // Pagination (M-11): search/filter run over loaded parcels;
          // this loads the next server page and appends it.
          if (parcelController.hasMore.value)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: OutlinedButton.icon(
                onPressed: parcelController.isLoadingMore.value
                    ? null
                    : () => parcelController.loadMoreParcels(),
                icon: parcelController.isLoadingMore.value
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.expand_more, size: 20),
                label: Text(
                  parcelController.isLoadingMore.value
                      ? t('Loading more parcels...')
                      : t('Load more parcels'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  minimumSize: const Size(double.infinity, 48),
                  side: BorderSide(
                    color: AppColors.primary.withValues(alpha: 0.5),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // TAB 1: Cash Settlement View
  Widget _buildCodSettlementTab(
    bool isDark,
    Color cardColor,
    Color borderColor,
    Color textColor,
    Color subtextColor,
  ) {
    final cashCollectionParcels = parcelController.parcelsList
        .where((p) => p.isCod)
        .toList();
    // Summary numbers come from the server-wide stats aggregate,
    // never from folding loaded rows: cash on an unloaded page was
    // omitted and old deliveries mixed into today's figures (H10).
    // The log below still lists loaded COD parcels only.
    final stats = parcelController.stats.value;

    return RefreshIndicator(
      onRefresh: () async => parcelController.fetchParcels(),
      color: AppColors.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: 24,
        ),
        children: [
          Text(
            t('Cash Collection Summary'),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF064e3b), Color(0xFF047857)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.green.withOpacity(0.25),
                  blurRadius: 15,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('Delivered COD Cash Awaiting Branch Settlement'),
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(
                  formatMoney(
                    parcelController.stats.value.codTotal,
                    parcelController.stats.value.currencyCode ?? _currencyCode,
                  ),
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                if (stats.cashWarning case final warning?)
                  Text(warning, style: const TextStyle(color: Colors.white)),
                const Divider(color: Colors.white24, height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Delivered today: ${stats.deliveredToday}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    Text(
                      stats.codUnsettledCount != null
                          ? '${stats.codUnsettledCount} Awaiting settlement'
                          : 'Awaiting settlement',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 1-Tap WhatsApp Shift Handover Share Button
          ElevatedButton.icon(
            // Handover figures are the server-wide stats (unsettled
            // cash in hand), never a fold of loaded rows (H10).
            onPressed: _shareCodShiftSummary,
            icon: const Icon(Icons.share_rounded, size: 18),
            label: Text(
              t('Share Shift Handover on WhatsApp'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            t('COD Cash Log'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 10),
          if (parcelController.hasMore.value)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                t(
                  'Totals above cover all assigned parcels. This log '
                  'lists loaded parcels only — load more on the '
                  'parcels tab to see the rest.',
                ),
                style: TextStyle(color: subtextColor, fontSize: 12),
              ),
            ),
          if (cashCollectionParcels.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  t('No COD deliveries assigned.'),
                  style: TextStyle(color: subtextColor),
                ),
              ),
            )
          else
            ...cashCollectionParcels.map(
              (p) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${p.trackingNumber}',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            p.receiverName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: subtextColor, fontSize: 13),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${p.paymentInstruction} · ${p.status}${p.codSettled ? ' · Settled' : ''}',
                            style: TextStyle(
                              color: p.codSettled
                                  ? AppColors.accentGreen
                                  : subtextColor,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      p.cashInHand == null
                          ? '—'
                          : formatMoney(p.cashInHand!, p.currencyCode),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: p.status == 'Delivered'
                            ? (isDark
                                  ? AppColors.accentGreen
                                  : const Color(0xFF047857))
                            : (isDark
                                  ? AppColors.accentGold
                                  : const Color(0xFF92400E)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  // TAB 3: Rider Profile & System Info (Clean 3-Card Architecture)
  // ══════════════════════════════════════════════════════════════
  // 3B. WALLET TAB
  // ══════════════════════════════════════════════════════════════
  Widget _buildWalletTab(
    BuildContext context,
    bool isDark,
    Color cardColor,
    Color borderColor,
    Color textColor,
    Color subtextColor,
  ) {
    return Obx(() {
      if (walletController.isLoading.value) {
        return const Center(child: CircularProgressIndicator());
      }
      return RefreshIndicator(
        onRefresh: () => walletController.fetchWallet(),
        color: AppColors.primary,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 100),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (walletController.loadError.value.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 40),
                child: Center(
                  child: Column(
                    children: [
                      const Icon(
                        Icons.cloud_off_rounded,
                        size: 60,
                        color: Colors.redAccent,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        walletController.loadError.value,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primary, Color(0xFF6f42c1)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.3),
                      blurRadius: 15,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('Pending Balance'),
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      formatMoney(
                        walletController.pendingBalance.value,
                        walletController.currencyCode.value,
                      ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (walletController.commissionRate.value != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        '${formatMoney(walletController.commissionRate.value!, walletController.currencyCode.value)} per delivered parcel · payments recorded by admin',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t('Total Earned'),
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              formatMoney(
                                walletController.totalEarned.value,
                                walletController.currencyCode.value,
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              t('Total Paid'),
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              formatMoney(
                                walletController.totalPaid.value,
                                walletController.currencyCode.value,
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                t('Commission History'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 12),
              if (walletController.history.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 40),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.inbox,
                          size: 60,
                          color: subtextColor.withOpacity(0.5),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          t('No commissions yet'),
                          style: TextStyle(color: subtextColor),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...walletController.history.map((tx) {
                  final isPaid = tx['status'] == 'paid';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isPaid
                                ? Colors.green.withOpacity(0.1)
                                : Colors.orange.withOpacity(0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isPaid ? Icons.check_circle : Icons.hourglass_top,
                            color: isPaid ? Colors.green : Colors.orange,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tx['tracking_number']?.toString() ?? 'Delivery',
                                style: TextStyle(
                                  color: textColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isPaid
                                    ? 'Marked paid ${tx['paid_at'] ?? ''}'
                                    : 'Pending since ${tx['date'] ?? ''}',
                                style: TextStyle(
                                  color: subtextColor,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '+ ${formatMoney(tx['amount'] as double, walletController.currencyCode.value)}',
                          style: TextStyle(
                            color: isPaid ? Colors.green : AppColors.primary,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ],
        ),
      );
    });
  }

  Widget _buildProfileTab(
    BuildContext context,
    bool isDark,
    Color cardColor,
    Color borderColor,
    Color textColor,
    Color subtextColor,
  ) {
    return ListView(
      padding: const EdgeInsets.only(left: 20, right: 20, top: 10, bottom: 24),
      children: [
        // CARD 1: ACCOUNT & SECURITY CARD
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    color: AppColors.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    t('Account & Security'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Center(
                child: Column(
                  children: [
                    Obx(() {
                      final avatar = authController.userAvatarUrl.value;
                      return GestureDetector(
                        onTap: () => _openAvatarPicker(context, isDark),
                        child: Stack(
                          children: [
                            Container(
                              width: 80,
                              height: 80,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const LinearGradient(
                                  colors: [
                                    AppColors.primary,
                                    AppColors.primaryLight,
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.primary.withOpacity(0.35),
                                    blurRadius: 15,
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(40),
                                child: avatar.isNotEmpty
                                    ? Image.network(
                                        avatar,
                                        fit: BoxFit.cover,
                                        errorBuilder: (ctx, err, stack) =>
                                            Center(
                                              child: Text(
                                                authController
                                                        .userName
                                                        .value
                                                        .isNotEmpty
                                                    ? authController
                                                          .userName
                                                          .value[0]
                                                          .toUpperCase()
                                                    : 'R',
                                                style: const TextStyle(
                                                  fontSize: 32,
                                                  fontWeight: FontWeight.bold,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                      )
                                    : Center(
                                        child: Text(
                                          authController
                                                  .userName
                                                  .value
                                                  .isNotEmpty
                                              ? authController.userName.value[0]
                                                    .toUpperCase()
                                              : 'R',
                                          style: const TextStyle(
                                            fontSize: 32,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                decoration: const BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.camera_alt,
                                  color: Colors.white,
                                  size: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 12),
                    Obx(
                      () => Text(
                        authController.userName.value,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Obx(
                      () => Text(
                        authController.userEmail.value,
                        style: TextStyle(fontSize: 13, color: subtextColor),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentGreen.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.accentGreen.withOpacity(0.3),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.fiber_manual_record,
                            size: 8,
                            color: AppColors.accentGreen,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            authController.userRole.value == 'picker'
                                ? t('Picker Account Active')
                                : t('Rider Account Active'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: AppColors.accentGreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Obx(
                () => _buildProfileTile(
                  icon: Icons.storefront_outlined,
                  title: t('Assigned Branch'),
                  subtitle:
                      '${authController.branchName.value} (${authController.branchCity.value})',
                  cardColor: Colors.transparent,
                  borderColor: Colors.transparent,
                  textColor: textColor,
                  subtextColor: subtextColor,
                ),
              ),
              Obx(
                () => _buildProfileTile(
                  icon: Icons.badge_outlined,
                  title: t('Name & Phone'),
                  subtitle:
                      '${authController.userName.value}'
                      '${authController.userPhone.value.isNotEmpty ? ' · ${authController.userPhone.value}' : ''}',
                  cardColor: Colors.transparent,
                  borderColor: Colors.transparent,
                  textColor: textColor,
                  subtextColor: subtextColor,
                  onTap: () => _openNamePhoneDialog(context, isDark),
                ),
              ),
              _buildProfileTile(
                icon: Icons.lock_reset_outlined,
                title: t('Update Password'),
                subtitle: t('Update Password'),
                cardColor: Colors.transparent,
                borderColor: Colors.transparent,
                textColor: textColor,
                subtextColor: subtextColor,
                onTap: () => _openChangePasswordDialog(context, isDark),
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // CARD 2: APP SETTINGS CARD
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.settings_suggest_outlined,
                    color: AppColors.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    t('App Settings & Preferences'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Obx(() {
                final lang = AppTranslations.resolveLanguageCode(
                  authController.selectedLanguage.value,
                );
                final match = supportedLanguages.where(
                  (l) => l['code'] == lang,
                );
                // A previously saved unsupported code falls back to
                // English in the UI, so the label says English too.
                final langLabel = match.isEmpty
                    ? 'English (Global Default 🌐)'
                    : '${match.first['name']} (${match.first['region']})';

                return _buildProfileTile(
                  icon: Icons.language_outlined,
                  title: t('Select App Language'),
                  subtitle: langLabel,
                  cardColor: Colors.transparent,
                  borderColor: Colors.transparent,
                  textColor: textColor,
                  subtextColor: subtextColor,
                  onTap: () => _openLanguageSelectorModal(context, isDark),
                );
              }),
              Obx(() {
                final pref = authController.themePreference.value;
                String prefLabel = t('Dark Mode');
                IconData prefIcon = Icons.dark_mode_outlined;
                if (pref == 'system') {
                  prefLabel = t('System Default');
                  prefIcon = Icons.brightness_auto_outlined;
                } else if (pref == 'light') {
                  prefLabel = t('Light Mode');
                  prefIcon = Icons.light_mode_outlined;
                }
                return _buildProfileTile(
                  icon: prefIcon,
                  title: t('Theme Preferences'),
                  subtitle: prefLabel,
                  cardColor: Colors.transparent,
                  borderColor: Colors.transparent,
                  textColor: textColor,
                  subtextColor: subtextColor,
                  onTap: () => _openThemeSelectorModal(context, isDark),
                );
              }),
              FutureBuilder<bool>(
                future: LocationService.hasConsent(),
                builder: (context, snapshot) {
                  final enabled = snapshot.data ?? false;
                  return Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: const Icon(
                        Icons.location_on_outlined,
                        color: AppColors.primary,
                      ),
                      title: Text(
                        t('Share live location during delivery'),
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                      subtitle: Text(
                        t(
                          'Only while a parcel is Out for Delivery. Turn off any time.',
                        ),
                        style: TextStyle(color: subtextColor),
                      ),
                      value: enabled,
                      onChanged: (value) async {
                        await LocationService.setSharingConsent(value);
                        (context as Element).markNeedsBuild();
                      },
                    ),
                  );
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // CARD 3: ABOUT & POLICIES CARD
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    t('About & System Policies'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: textColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildProfileTile(
                icon: Icons.speed_outlined,
                title: t('App Version'),
                subtitle:
                    'v${AppConstants.appVersion} (${AppConstants.companyName})',
                cardColor: Colors.transparent,
                borderColor: Colors.transparent,
                textColor: textColor,
                subtextColor: subtextColor,
              ),
              _buildProfileTile(
                icon: Icons.gavel_outlined,
                title: t('Terms of Service'),
                subtitle: t('Read driver terms & service policies'),
                cardColor: Colors.transparent,
                borderColor: Colors.transparent,
                textColor: textColor,
                subtextColor: subtextColor,
                onTap: () => _launchExternalUrl(
                  '${AppConstants.baseUrl}terms-and-conditions',
                ),
              ),
              _buildProfileTile(
                icon: Icons.privacy_tip_outlined,
                title: t('Privacy Policy'),
                subtitle: t('Data usage & privacy standards'),
                cardColor: Colors.transparent,
                borderColor: Colors.transparent,
                textColor: textColor,
                subtextColor: subtextColor,
                onTap: () =>
                    _launchExternalUrl('${AppConstants.baseUrl}privacy-policy'),
              ),
              _buildProfileTile(
                icon: Icons.delete_sweep_outlined,
                title: t('Data Deletion'),
                subtitle: t('Account & data deletion options'),
                cardColor: Colors.transparent,
                borderColor: Colors.transparent,
                textColor: textColor,
                subtextColor: subtextColor,
                onTap: () =>
                    _launchExternalUrl('${AppConstants.baseUrl}data-deletion'),
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),
        ElevatedButton.icon(
          onPressed: () => _confirmLogout(context, isDark),
          icon: const Icon(Icons.logout, color: Colors.white),
          label: Text(
            t('Sign Out of Device'),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFEF4444),
            foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ],
    );
  }

  // Camera QR Scanner Modal Sheet Function
  String _extractTrackingCode(String raw) {
    final value = raw.trim();
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) {
      final segments = uri.pathSegments.where((e) => e.isNotEmpty).toList();
      if (segments.isNotEmpty) return segments.last;
      final q =
          uri.queryParameters['tracking'] ??
          uri.queryParameters['tracking_number'] ??
          uri.queryParameters['code'];
      if (q != null && q.isNotEmpty) return q;
    }
    return value;
  }

  void _openCameraQrScanner(BuildContext context, bool isDark) {
    _qrScanHandled.value = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.cardBg : AppColorsLight.cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Container(
          height: 420,
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    t('Scan Parcel QR / Barcode'),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : AppColorsLight.textMain,
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.close,
                      color: isDark ? Colors.white70 : AppColorsLight.textMuted,
                    ),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Stack(
                    children: [
                      MobileScanner(
                        onDetect: (capture) {
                          if (_qrScanHandled.value) return;
                          final List<Barcode> barcodes = capture.barcodes;
                          for (final barcode in barcodes) {
                            final raw = barcode.rawValue;
                            if (raw != null && raw.isNotEmpty) {
                              _qrScanHandled.value = true;
                              // AWB labels encode a tracking URL; extract
                              // the tracking number from it.
                              final code = _extractTrackingCode(raw);
                              parcelController.searchParcels(code);
                              selectedNavIndex.value =
                                  0; // Switch to Deliveries
                              Navigator.pop(ctx);
                              Get.snackbar(
                                'QR Scanned! 📦',
                                'Tracking Code: $code',
                                snackPosition: SnackPosition.BOTTOM,
                                backgroundColor: AppColors.primary,
                                colorText: Colors.white,
                              );
                              break;
                            }
                          }
                        },
                      ),
                      Center(
                        child: Container(
                          width: 180,
                          height: 180,
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: AppColors.primary,
                              width: 2.5,
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Point camera at QR code. Scanned code will auto-fill input & search.',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark
                      ? const Color(0xFFd4d4d8)
                      : AppColorsLight.textMuted,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProfileTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color cardColor,
    required Color borderColor,
    required Color textColor,
    required Color subtextColor,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primary, size: 24),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: textColor,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: subtextColor, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiCard(
    String label,
    String value,
    IconData icon,
    Color color,
    Color cardColor,
    Color borderColor,
    Color subtextColor,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: subtextColor),
                ),
              ),
              Icon(icon, size: 18, color: color),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPill(
    String title,
    String value,
    Color cardColor,
    Color borderColor,
    Color subtextColor,
  ) {
    return Obx(() {
      final isSelected = parcelController.activeFilter.value == value;
      return GestureDetector(
        onTap: () => parcelController.applyFilter(value),
        child: Container(
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? AppColors.primary : borderColor,
            ),
          ),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: isSelected ? Colors.white : subtextColor,
            ),
          ),
        ),
      );
    });
  }

  Widget _buildParcelCard(
    BuildContext context,
    ParcelModel p,
    bool isDark,
    Color cardColor,
    Color borderColor,
    Color textColor,
    Color subtextColor,
  ) {
    final bool isDelivered = p.status == 'Delivered';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isDelivered
              ? AppColors.accentGreen.withOpacity(0.35)
              : borderColor,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 4,
            children: [
              Text(
                '#${p.trackingNumber}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                  fontSize: 15,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: isDelivered
                      ? AppColors.accentGreen.withOpacity(0.2)
                      : AppColors.accentGold.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  p.status,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    // Light mode: deep variants of the same hues —
                    // accentGold/accentGreen on white are ~2.2:1 and
                    // unreadable in sunlight.
                    color: isDelivered
                        ? (isDark
                              ? AppColors.accentGreen
                              : const Color(0xFF047857))
                        : (isDark
                              ? AppColors.accentGold
                              : const Color(0xFF92400E)),
                  ),
                ),
              ),
            ],
          ),
          if (p.routeSequence != null && !p.isTerminal) ...[
            const SizedBox(height: 8),
            Wrap(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentBlue.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.accentBlue.withOpacity(0.4),
                    ),
                  ),
                  child: Text(
                    'Route stop ${p.routeSequence}'
                    '${p.routeLegKm != null ? ' · ${p.routeLegKm!.toStringAsFixed(1)} km from previous stop' : ''}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppColors.accentBlue,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 10),

          Text(
            p.receiverName,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.location_on, size: 16, color: Colors.redAccent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  p.receiverAddress,
                  style: TextStyle(fontSize: 13, color: subtextColor),
                ),
              ),
            ],
          ),
          if (p.status == 'Pending' &&
              (p.senderAddress.isNotEmpty || p.senderPhone.isNotEmpty)) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.storefront_outlined,
                  size: 16,
                  color: AppColors.accentBlue,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pickup: ${p.senderName}'
                    '${p.senderAddress.isNotEmpty ? ' · ${p.senderAddress}' : ''}'
                    '${p.senderPhone.isNotEmpty ? ' · ${p.senderPhone}' : ''}',
                    style: TextStyle(fontSize: 13, color: subtextColor),
                  ),
                ),
              ],
            ),
          ],
          if (p.serviceType.isNotEmpty ||
              p.weightKg != null ||
              p.expectedDeliveryDate.isNotEmpty ||
              p.parcelDescription.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (p.serviceType.isNotEmpty) p.serviceType,
                if (p.weightKg != null) '${p.weightKg!.toStringAsFixed(1)} kg',
                if (p.expectedDeliveryDate.isNotEmpty)
                  'Expected: ${p.expectedDeliveryDate}',
                if (p.parcelDescription.isNotEmpty) p.parcelDescription,
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: subtextColor),
            ),
          ],
          const SizedBox(height: 14),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t('Payment Mode'),
                      style: TextStyle(fontSize: 11, color: subtextColor),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      p.isCod && !p.codSettled && !p.isTerminal
                          ? '${p.paymentInstruction} (${formatMoney(p.codDue, p.currencyCode)})'
                          : p.paymentInstruction,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.accentGreen,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Call / WhatsApp / Navigate: 48px labelled buttons with
          // semantics + tooltip, usable with gloves in sunlight.
          // Light mode uses deep variants (WhatsApp lightGreenAccent
          // on white was 1.21:1 — effectively invisible).
          Row(
            children: [
              Expanded(
                child: _buildActionButton(
                  icon: Icons.phone,
                  label: t('Call'),
                  color: isDark
                      ? AppColors.accentGreen
                      : const Color(0xFF047857),
                  onTap: () => _makePhoneCall(p.receiverPhone),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildActionButton(
                  icon: Icons.chat_bubble_outline,
                  label: t('WhatsApp'),
                  color: isDark
                      ? Colors.lightGreenAccent
                      : const Color(0xFF0E7C61),
                  onTap: () => _openWhatsApp(
                    p.receiverPhone,
                    customerName: p.receiverName,
                    trackingNumber: p.trackingNumber,
                    codAmount: p.isCod && !p.codSettled && !p.isTerminal
                        ? p.codDue
                        : null,
                    currencyCode: p.currencyCode,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildActionButton(
                  icon: Icons.navigation_outlined,
                  label: t('Navigate'),
                  color: isDark
                      ? AppColors.accentBlue
                      : AppColorsLight.accentBlue,
                  onTap: () => _openMap(p.receiverAddress, parcel: p),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Status actions follow the server transition map exactly:
          // Pending -> Picked Up -> Out for Delivery -> Delivered /
          // Returned. Terminal parcels get no action, and every
          // customer-visible change asks for confirmation first.
          if (isDelivered)
            ElevatedButton.icon(
              onPressed: null,
              icon: const Icon(Icons.check_circle, size: 18),
              label: Text(
                t('Delivered (POD Verified)'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accentGreen.withOpacity(0.18),
                foregroundColor: AppColors.accentGreen,
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            )
          else if (p.isTerminal)
            ElevatedButton.icon(
              onPressed: null,
              icon: const Icon(Icons.assignment_return_outlined, size: 18),
              label: Text(
                p.status,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            )
          else if (p.canPickUp)
            ElevatedButton.icon(
              onPressed: () => _confirmStatusChange(
                context,
                p,
                status: 'Picked Up',
                title: 'Confirm pickup',
                message:
                    'Mark parcel #${p.trackingNumber} as picked up'
                    '${p.senderAddress.isNotEmpty ? ' from ${p.senderName} (${p.senderAddress})' : ' from the branch'}?',
                description: 'Picked up by driver',
              ),
              icon: const Icon(Icons.inventory_2_outlined, size: 18),
              label: Text(
                t('Mark Picked Up'),
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accentBlue,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 46),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            )
          else if (p.canStartDelivery)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _confirmStatusChange(
                    context,
                    p,
                    status: 'Out for Delivery',
                    title: 'Start delivery?',
                    message:
                        'Start delivery for #${p.trackingNumber}? '
                        'You will need the recipient’s six-digit code at handover. '
                        'Location sharing depends on tracking settings.',
                    description: 'Out for Delivery',
                  ),
                  icon: const Icon(Icons.local_shipping_outlined, size: 18),
                  label: Text(
                    t('Start Delivery (Out for Delivery)'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.accentGold,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _confirmReturned(context, p),
                  icon: const Icon(Icons.assignment_return_outlined, size: 18),
                  label: Text(
                    t('Mark Returned'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                    minimumSize: const Size(double.infinity, 42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            )
          else if (!p.isOutForDelivery)
            // Unknown/other status: never offer POD the server will reject.
            ElevatedButton.icon(
              onPressed: null,
              icon: const Icon(Icons.info_outline, size: 18),
              label: Text(
                p.status,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _showPodBottomSheet(
                    context,
                    p,
                    cardColor,
                    borderColor,
                    textColor,
                    subtextColor,
                  ),
                  icon: const Icon(Icons.camera_alt, size: 18),
                  label: Text(
                    t('Mark Delivered & POD'),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 46),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                if (p.otpExpired) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _confirmStatusChange(
                      context,
                      p,
                      status: 'Out for Delivery',
                      title: 'Resend delivery OTP?',
                      message:
                          'The delivery code for parcel '
                          '#${p.trackingNumber} has expired. A new '
                          '6-digit code will be requested. Confirm receipt before handover.',
                      description: 'Out for Delivery (OTP reissued)',
                    ),
                    icon: const Icon(Icons.pin_outlined, size: 18),
                    label: Text(
                      t('Resend Delivery OTP'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.accentGold,
                      side: const BorderSide(color: AppColors.accentGold),
                      minimumSize: const Size(double.infinity, 42),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => _confirmReturned(context, p),
                  icon: const Icon(Icons.assignment_return_outlined, size: 18),
                  label: Text(
                    t('Mark Returned'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent),
                    minimumSize: const Size(double.infinity, 42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _confirmStatusChange(
    BuildContext context,
    ParcelModel p, {
    required String status,
    required String title,
    required String message,
    required String description,
  }) async {
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await parcelController.submitPod(
      parcelId: p.id,
      trackingNumber: p.trackingNumber,
      status: status,
      receiverName: p.receiverName,
      description: description,
    );
  }

  /// Returned is terminal and customer-visible, so it needs an explicit
  /// confirmation and a reason for dispatch.
  Future<void> _confirmReturned(BuildContext context, ParcelModel p) async {
    final reason = await Get.dialog<String>(
      SimpleDialog(
        title: Text('Mark as returned?'.localize()),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text(
              '#${p.trackingNumber} · ${"This return is final. Choose a reason.".localize()}',
            ),
          ),
          for (final option in returnReasons.entries)
            SimpleDialogOption(
              onPressed: () => Get.back(result: option.key),
              child: Text(option.value.localize()),
            ),
          SimpleDialogOption(
            onPressed: () => Get.back(),
            child: Text('Cancel'.localize()),
          ),
        ],
      ),
    );
    if (reason == null) return;
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: Text('Mark as returned?'.localize()),
        content: Text(
          '#${p.trackingNumber} · ${returnReasons[reason]!.localize()}',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Cancel'.localize()),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            child: Text('Mark Returned'.localize()),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await parcelController.submitPod(
      parcelId: p.id,
      trackingNumber: p.trackingNumber,
      status: 'Returned',
      receiverName: p.receiverName,
      description: returnDescription(reason),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: color.withOpacity(0.14),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withOpacity(0.35)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Displays the interactive Proof of Delivery (POD) modal bottom sheet.
  ///
  /// Capture Components:
  /// 1. Recipient Name: Verifies physical consignee identity.
  /// 2. Delivery OTP: A recipient code is required for every new delivery.
  /// 3. Photo Proof: High-resolution camera or gallery image; server watermarks tracking # and UTC timestamp.
  /// 4. Digital Signature: Interactive vector touch pad exporting non-repudiation PNG bytes.
  void _showPodBottomSheet(
    BuildContext context,
    ParcelModel p,
    Color cardColor,
    Color borderColor,
    Color textColor,
    Color subtextColor,
  ) {
    File? selectedPhoto;
    // M-1: the sheet stays open until the submit result is known.
    // isSubmitting disables submit/close (double-tap guard) and
    // submitError shows the failure inside the sheet while photo,
    // signature, OTP and cash stay exactly as entered.
    bool isSubmitting = false;
    String? submitError;
    final TextEditingController nameController = TextEditingController(
      text: p.receiverName,
    );
    final TextEditingController descController = TextEditingController();
    final TextEditingController otpController = TextEditingController();
    // The expected amount is a hint. Require the actual count, including zero.
    final cashController = TextEditingController();
    final ImagePicker picker = ImagePicker();

    final SignatureController signatureController = SignatureController(
      penStrokeWidth: 3,
      penColor: Colors.black,
      exportBackgroundColor: Colors.white,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      // Not swipe/backdrop dismissible: an accidental dismiss during
      // submit would lose the captured evidence (M-1). The X button
      // closes it whenever a submit is not in flight.
      isDismissible: false,
      enableDrag: false,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final isDark = cardColor.computeLuminance() < 0.5;
        return StatefulBuilder(
          builder: (context, setState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Proof of Delivery (POD)',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close, color: subtextColor),
                          tooltip: t('Cancel'),
                          onPressed: isSubmitting
                              ? null
                              : () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    Text(
                      t('Receiver Name *'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameController,
                      style: TextStyle(color: textColor),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: isDark
                            ? AppColors.background
                            : AppColorsLight.background,
                        contentPadding: const EdgeInsets.all(16),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderColor),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    Text(
                      t('Photo Proof (Camera or Gallery)'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () async {
                              final XFile? photo = await _pickPhoto(
                                ctx,
                                picker,
                                ImageSource.camera,
                                size: 1600,
                                quality: 80,
                              );
                              if (photo != null && ctx.mounted) {
                                setState(() {
                                  selectedPhoto = File(photo.path);
                                });
                              }
                            },
                            child: Container(
                              height: 90,
                              decoration: BoxDecoration(
                                color: AppColors.primary.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.primary.withOpacity(0.4),
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.camera_alt,
                                    size: 26,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    t('Camera'),
                                    style: const TextStyle(
                                      color: AppColors.primary,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: GestureDetector(
                            onTap: () async {
                              final XFile? photo = await _pickPhoto(
                                ctx,
                                picker,
                                ImageSource.gallery,
                                size: 1600,
                                quality: 80,
                              );
                              if (photo != null && ctx.mounted) {
                                setState(() {
                                  selectedPhoto = File(photo.path);
                                });
                              }
                            },
                            child: Container(
                              height: 90,
                              decoration: BoxDecoration(
                                color: AppColors.accentBlue.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppColors.accentBlue.withOpacity(0.4),
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.photo_library,
                                    size: 26,
                                    color: AppColors.accentBlue,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    t('Gallery'),
                                    style: const TextStyle(
                                      color: AppColors.accentBlue,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (selectedPhoto != null) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(
                          selectedPhoto!,
                          height: 120,
                          width: double.infinity,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          t('Customer Digital Signature'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                        GestureDetector(
                          onTap: () => signatureController.clear(),
                          child: Text(
                            t('Clear Pad'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.redAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        height: 100,
                        color: Colors.white,
                        child: Signature(
                          controller: signatureController,
                          height: 100,
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    if (p.requiresOtp) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            t('Delivery OTP *'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                          ),
                          Row(
                            children: [
                              GestureDetector(
                                onTap: () async {
                                  final data = await Clipboard.getData(
                                    Clipboard.kTextPlain,
                                  );
                                  if (data != null &&
                                      data.text != null &&
                                      data.text!.isNotEmpty) {
                                    otpController.text = data.text!.replaceAll(
                                      RegExp(r'[^0-9]'),
                                      '',
                                    );
                                    Get.snackbar(
                                      'OTP',
                                      'Pasted OTP from clipboard',
                                      snackPosition: SnackPosition.BOTTOM,
                                      duration: const Duration(seconds: 1),
                                    );
                                  }
                                },
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.paste_rounded,
                                      size: 15,
                                      color: AppColors.accentBlue,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      t('Paste'),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.accentBlue,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              GestureDetector(
                                onTap: () async {
                                  final scanned = await Get.to(
                                    () => const QrScannerView(),
                                  );
                                  if (scanned != null) {
                                    String code = scanned.toString().trim();
                                    otpController.text = code.replaceAll(
                                      RegExp(r'[^0-9]'),
                                      '',
                                    );
                                  }
                                },
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.qr_code_scanner,
                                      size: 15,
                                      color: AppColors.primary,
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      t('Scan QR'),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: otpController,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 6,
                          fontFamily: 'monospace',
                        ),
                        decoration: InputDecoration(
                          hintText: '• • • • • •',
                          hintStyle: TextStyle(
                            color: subtextColor,
                            letterSpacing: 6,
                          ),
                          filled: true,
                          fillColor: isDark
                              ? AppColors.background
                              : AppColorsLight.background,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: AppColors.primary,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    if (p.isCod) ...[
                      Text(
                        t('Cash Collected *'),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: cashController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: TextStyle(color: textColor),
                        decoration: InputDecoration(
                          hintText: formatMoneyAmount(p.codDue, p.currencyCode),
                          hintStyle: TextStyle(color: subtextColor),
                          suffixText: p.currencyCode,
                          suffixStyle: TextStyle(color: subtextColor),
                          filled: true,
                          fillColor: isDark
                              ? AppColors.background
                              : AppColorsLight.background,
                          contentPadding: const EdgeInsets.all(16),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: borderColor),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t(
                          'Enter the cash received, or 0 if none (e.g. 12.50).',
                        ),
                        style: TextStyle(fontSize: 11, color: subtextColor),
                      ),
                      const SizedBox(height: 14),
                    ],

                    Text(
                      t('Delivery Remarks / Notes'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: descController,
                      style: TextStyle(color: textColor),
                      decoration: InputDecoration(
                        hintText: 'e.g. Handed over to recipient in person',
                        hintStyle: TextStyle(color: subtextColor),
                        filled: true,
                        fillColor: isDark
                            ? AppColors.background
                            : AppColorsLight.background,
                        contentPadding: const EdgeInsets.all(16),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: borderColor),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    if (submitError != null) ...[
                      Semantics(
                        liveRegion: true,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: Colors.redAccent.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.error_outline,
                                size: 20,
                                color: Colors.redAccent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  submitError!,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.redAccent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    ElevatedButton(
                      onPressed: isSubmitting
                          ? null
                          : () async {
                              void fail(String message) {
                                if (!ctx.mounted) return;
                                setState(() => submitError = message);
                              }

                              if (nameController.text.trim().isEmpty) {
                                fail('Please enter Receiver Name');
                                return;
                              }
                              if (selectedPhoto == null) {
                                fail(
                                  'Capture or select a delivery photo '
                                  'before completing delivery.',
                                );
                                return;
                              }
                              double? cashCollected;
                              if (p.isCod) {
                                cashCollected = parseCollectedUsd(
                                  cashController.text,
                                );
                                if (cashCollected == null) {
                                  fail(
                                    t(
                                      'Enter the cash received, or 0 if none (e.g. 12.50).',
                                    ),
                                  );
                                  return;
                                }
                              }
                              if (p.requiresOtp &&
                                  !RegExp(
                                    r'^[0-9]{6}$',
                                  ).hasMatch(otpController.text.trim())) {
                                fail(
                                  'Enter the 6-digit code sent to the '
                                  'customer.',
                                );
                                return;
                              }
                              if (p.isCod &&
                                  cashCollected != null &&
                                  (cashCollected - p.codDue).abs() > 0.009) {
                                final confirmed = await Get.dialog<bool>(
                                  AlertDialog(
                                    title: const Text('Cash amount differs'),
                                    content: Text(
                                      'Expected ${formatMoney(p.codDue, p.currencyCode)}, '
                                      'you entered '
                                      '${formatMoney(cashCollected, p.currencyCode)}. '
                                      'The difference will be recorded as a '
                                      'settlement variance. Continue?',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Get.back(result: false),
                                        child: const Text('Recount'),
                                      ),
                                      ElevatedButton(
                                        onPressed: () => Get.back(result: true),
                                        child: const Text('Record variance'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed != true) return;
                              }
                              if (signatureController.isEmpty) {
                                fail(
                                  'Please collect the recipient signature '
                                  'before completing delivery.',
                                );
                                return;
                              }

                              final signatureBytes = await signatureController
                                  .toPngBytes();
                              if (signatureBytes == null ||
                                  signatureBytes.isEmpty) {
                                fail(
                                  'The signature could not be captured. '
                                  'Please sign again.',
                                );
                                return;
                              }

                              // M-1: sheet stays open, button shows
                              // loading and is disabled, until the
                              // result is known. Only success (or a
                              // queued offline/retryable save, which
                              // submitPod reports as true) closes it;
                              // failure keeps every entry in place.
                              if (!ctx.mounted) return;
                              setState(() {
                                isSubmitting = true;
                                submitError = null;
                              });
                              bool ok;
                              try {
                                ok = await parcelController.submitPod(
                                  parcelId: p.id,
                                  trackingNumber: p.trackingNumber,
                                  status: 'Delivered',
                                  receiverName: nameController.text.trim(),
                                  description: descController.text.trim(),
                                  deliveryOtp: otpController.text.trim(),
                                  photoFile: selectedPhoto,
                                  signatureBytes: signatureBytes,
                                  cashCollected: cashCollected,
                                  expectedAtCapture: p.codDue,
                                );
                              } catch (_) {
                                ok = false;
                              }
                              if (!ctx.mounted) return;
                              if (ok) {
                                Navigator.pop(ctx);
                              } else {
                                setState(() {
                                  isSubmitting = false;
                                  submitError =
                                      parcelController
                                          .lastPodError
                                          .value
                                          .isNotEmpty
                                      ? parcelController.lastPodError.value
                                      : 'Submission failed. Your photo, '
                                            'signature and entries are '
                                            'still here — please try again.';
                                });
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: AppColors.primary.withValues(
                          alpha: 0.55,
                        ),
                        disabledForegroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: isSubmitting
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  t('Submitting...'),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              t('Submit POD & Mark Delivered'),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openNamePhoneDialog(BuildContext context, bool isDark) {
    final nameController = TextEditingController(
      text: authController.userName.value,
    );
    final phoneController = TextEditingController(
      text: authController.userPhone.value,
    );
    Get.dialog(
      AlertDialog(
        title: const Text('Name & Phone'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              controller: phoneController,
              keyboardType: TextInputType.phone,
              maxLength: 30,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Get.back(), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              if (nameController.text.trim().isEmpty) {
                Get.snackbar(
                  'Validation',
                  'Name cannot be empty.',
                  snackPosition: SnackPosition.BOTTOM,
                );
                return;
              }
              Get.back();
              await authController.updateNamePhone(
                nameController.text,
                phoneController.text,
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _confirmLogout(BuildContext context, bool isDark) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? AppColors.cardBg : AppColorsLight.cardBg,
        title: Text(
          t('Sign Out'),
          style: TextStyle(
            color: isDark ? Colors.white : AppColorsLight.textMain,
          ),
        ),
        content: Text(
          t('Are you sure you want to sign out of the Driver App?'),
          style: TextStyle(
            color: isDark ? const Color(0xFFd4d4d8) : AppColorsLight.textMuted,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              t('Cancel'),
              style: TextStyle(
                color: isDark ? Colors.white70 : AppColorsLight.textMuted,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              authController.logout();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            child: Text(t('Sign Out'), style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _launchExternalUrl(String urlString) async {
    try {
      final Uri url = Uri.parse(urlString);
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        await launchUrl(url);
      }
    } catch (e) {
      Get.snackbar(
        'Link',
        'Opening $urlString...',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void _makePhoneCall(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleanPhone.isEmpty) return;
    final Uri url = Uri.parse('tel:$cleanPhone');
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await launchUrl(url);
      }
    } catch (e) {
      Get.snackbar(
        'Dialer',
        'Opening phone dialer ($cleanPhone)...',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void _openWhatsApp(
    String phone, {
    String? customerName,
    String? trackingNumber,
    double? codAmount,
    String currencyCode = 'USD',
  }) async {
    var cleanPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanPhone.startsWith('00')) cleanPhone = cleanPhone.substring(2);
    // Local format (leading 0) needs a country code for wa.me; buyers
    // set DEFAULT_COUNTRY_CODE at build time (e.g. 92, 971, 44).
    if (cleanPhone.startsWith('0') &&
        AppConstants.defaultCountryCode.isNotEmpty) {
      cleanPhone =
          '${AppConstants.defaultCountryCode}${cleanPhone.substring(1)}';
    }
    if (cleanPhone.isEmpty) {
      Get.snackbar(
        'WhatsApp',
        'No phone number on this parcel.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    String query = '';
    if (trackingNumber != null && trackingNumber.isNotEmpty) {
      final nameGreeting =
          (customerName != null &&
              customerName.isNotEmpty &&
              customerName != 'N/A')
          ? 'Hello $customerName! '
          : 'Hello! ';
      final codNote = codAmount == null
          ? ''
          : codAmount > 0
          ? ' Cash to collect (COD): ${formatMoney(codAmount, currencyCode)}.'
          : ' No cash to collect (COD amount is zero).';
      final msg =
          '$nameGreeting This is your ${AppConstants.companyName} rider regarding package #$trackingNumber.$codNote I will be arriving at your delivery address shortly.';
      query = '?text=${Uri.encodeComponent(msg)}';
    }

    final Uri url = Uri.parse('https://wa.me/$cleanPhone$query');
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await launchUrl(url);
      }
    } catch (e) {
      Get.snackbar(
        'WhatsApp',
        'Opening WhatsApp chat ($cleanPhone)...',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void _shareCodShiftSummary() async {
    // Server-wide stats only (H10): loaded-row folds omitted cash
    // on unloaded pages and counted old deliveries as today's.
    final summary = buildShiftHandoverSummary(
      companyName: AppConstants.companyName,
      appName: AppConstants.appName,
      riderName: authController.userName.value,
      branchName: authController.branchName.value,
      date: parcelController.stats.value.shiftDate ?? '—',
      currencyCode: parcelController.stats.value.currencyCode ?? _currencyCode,
      stats: parcelController.stats.value,
    );

    final Uri url = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent(summary)}',
    );
    try {
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        await launchUrl(url);
      }
    } catch (e) {
      Get.snackbar('Shift Summary', 'Ready to share shift handover report.');
    }
  }

  void _openMap(String address, {ParcelModel? parcel}) async {
    // Exact receiver coordinates beat geocoding the address text,
    // which can pin the wrong street in dense areas.
    final destination = (parcel != null && parcel.hasReceiverCoordinates)
        ? '${parcel.receiverLatitude},${parcel.receiverLongitude}'
        : address;
    if (destination.isEmpty) return;
    final Uri url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(destination)}',
    );
    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await launchUrl(url);
      }
    } catch (e) {
      Get.snackbar(
        'Maps',
        'Opening map for $address...',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void _openAvatarPicker(BuildContext context, bool isDark) {
    final ImagePicker picker = ImagePicker();
    final cardColor = isDark ? AppColors.cardBg : AppColorsLight.cardBg;
    final borderColor = isDark
        ? AppColors.cardBorder
        : AppColorsLight.cardBorder;
    final textColor = isDark ? Colors.white : AppColorsLight.textMain;
    final subtextColor = isDark
        ? const Color(0xFFd4d4d8)
        : AppColorsLight.textMuted;

    final List<Map<String, String>> presets = [
      {
        'name': 'Orbit',
        'url': 'https://api.dicebear.com/9.x/bottts-neutral/png?seed=orbit-01',
      },
      {
        'name': 'Nova',
        'url': 'https://api.dicebear.com/9.x/bottts-neutral/png?seed=orbit-02',
      },
      {
        'name': 'Pixel',
        'url': 'https://api.dicebear.com/9.x/bottts-neutral/png?seed=orbit-03',
      },
      {
        'name': 'Echo',
        'url': 'https://api.dicebear.com/9.x/bottts-neutral/png?seed=orbit-04',
      },
      {
        'name': 'Mint',
        'url': 'https://api.dicebear.com/9.x/bottts-neutral/png?seed=orbit-05',
      },
      {
        'name': 'Solar',
        'url': 'https://api.dicebear.com/9.x/bottts-neutral/png?seed=orbit-06',
      },
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: borderColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                t('Choose Profile Picture'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                t('Upload a custom photo or pick an official website avatar'),
                style: TextStyle(fontSize: 12, color: subtextColor),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        final XFile? photo = await _pickPhoto(
                          context,
                          picker,
                          ImageSource.camera,
                          size: 800,
                        );
                        if (photo != null) {
                          authController.updateAvatar(
                            avatarFile: File(photo.path),
                          );
                        }
                      },
                      icon: const Icon(
                        Icons.camera_alt,
                        color: Colors.white,
                        size: 18,
                      ),
                      label: Text(t('Camera')),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        final XFile? photo = await _pickPhoto(
                          context,
                          picker,
                          ImageSource.gallery,
                          size: 800,
                        );
                        if (photo != null) {
                          authController.updateAvatar(
                            avatarFile: File(photo.path),
                          );
                        }
                      },
                      icon: const Icon(
                        Icons.photo_library,
                        color: Colors.white,
                        size: 18,
                      ),
                      label: Text(t('Gallery')),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryLight,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  t('Website Preset Avatars'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.9,
                ),
                itemCount: presets.length,
                itemBuilder: (c, idx) {
                  final p = presets[idx];
                  return InkWell(
                    onTap: () {
                      Navigator.pop(ctx);
                      authController.updateAvatar(presetAvatar: p['url']);
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: Image.network(
                              p['url']!,
                              width: 48,
                              height: 48,
                              errorBuilder: (context, error, stackTrace) =>
                                  const Icon(
                                    Icons.person,
                                    color: AppColors.primary,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            p['name']!,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
            ],
          ),
        );
      },
    );
  }

  void _openLanguageSelectorModal(BuildContext context, bool isDark) {
    final cardColor = isDark ? AppColors.cardBg : AppColorsLight.cardBg;
    final borderColor = isDark
        ? AppColors.cardBorder
        : AppColorsLight.cardBorder;
    final textColor = isDark ? Colors.white : AppColorsLight.textMain;
    final subtextColor = isDark
        ? const Color(0xFFd4d4d8)
        : AppColorsLight.textMuted;

    const List<Map<String, String>> languages = supportedLanguages;

    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: borderColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                t('Select App Language'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                t('Choose your preferred language for the Rider Portal'),
                style: TextStyle(fontSize: 12, color: subtextColor),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: languages.length,
                  separatorBuilder: (c, i) => const Divider(height: 1),
                  itemBuilder: (c, idx) {
                    final item = languages[idx];
                    return Obx(() {
                      final isSelected =
                          authController.selectedLanguage.value == item['code'];
                      return ListTile(
                        onTap: () async {
                          final code = item['code']!;
                          if (!languageActuallyApplies(code)) {
                            Get.snackbar(
                              'Language unavailable',
                              '${item['name']} is not available in this '
                                  'build yet.',
                              snackPosition: SnackPosition.BOTTOM,
                            );
                            return;
                          }
                          try {
                            await authController.setAppLanguage(code);
                          } catch (_) {
                            // Fall through to the applied check below.
                          }
                          if (!ctx.mounted) return;
                          Navigator.pop(ctx);
                          if (authController.selectedLanguage.value == code) {
                            Get.snackbar(
                              'Language Updated',
                              'App language set to ${item['name']}',
                              snackPosition: SnackPosition.BOTTOM,
                              backgroundColor: AppColors.primary,
                              colorText: Colors.white,
                            );
                          } else {
                            Get.snackbar(
                              'Language not changed',
                              'The language could not be applied. '
                                  'Please try again.',
                              snackPosition: SnackPosition.BOTTOM,
                            );
                          }
                        },
                        title: Text(
                          item['name']!,
                          style: TextStyle(
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: textColor,
                          ),
                        ),
                        subtitle: Text(
                          item['region']!,
                          style: TextStyle(fontSize: 11, color: subtextColor),
                        ),
                        trailing: isSelected
                            ? const Icon(
                                Icons.check_circle,
                                color: AppColors.primary,
                              )
                            : null,
                      );
                    });
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openThemeSelectorModal(BuildContext context, bool isDark) {
    final cardColor = isDark ? AppColors.cardBg : AppColorsLight.cardBg;
    final borderColor = isDark
        ? AppColors.cardBorder
        : AppColorsLight.cardBorder;
    final textColor = isDark ? Colors.white : AppColorsLight.textMain;
    final subtextColor = isDark
        ? const Color(0xFFd4d4d8)
        : AppColorsLight.textMuted;

    showModalBottomSheet(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Obx(() {
          final currentMode = authController.themePreference.value;
          return Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: borderColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Theme Preference',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Choose your preferred visual appearance mode',
                  style: TextStyle(fontSize: 12, color: subtextColor),
                ),
                const SizedBox(height: 20),

                _buildThemeOptionTile(
                  title: t('System Theme (Auto)'),
                  subtitle: t('Matches device system light / dark settings'),
                  icon: Icons.brightness_auto,
                  isSelected: currentMode == 'system',
                  onTap: () {
                    authController.setThemePreference('system');
                    Navigator.pop(ctx);
                  },
                  textColor: textColor,
                  subtextColor: subtextColor,
                  borderColor: borderColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 10),

                _buildThemeOptionTile(
                  title: t('Dark Mode'),
                  subtitle: t('Sleek dark theme optimized for night duty'),
                  icon: Icons.dark_mode_outlined,
                  isSelected: currentMode == 'dark',
                  onTap: () {
                    authController.setThemePreference('dark');
                    Navigator.pop(ctx);
                  },
                  textColor: textColor,
                  subtextColor: subtextColor,
                  borderColor: borderColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 10),

                _buildThemeOptionTile(
                  title: t('Light Mode'),
                  subtitle: t(
                    'Clean high-contrast theme for daylight visibility',
                  ),
                  icon: Icons.light_mode_outlined,
                  isSelected: currentMode == 'light',
                  onTap: () {
                    authController.setThemePreference('light');
                    Navigator.pop(ctx);
                  },
                  textColor: textColor,
                  subtextColor: subtextColor,
                  borderColor: borderColor,
                  isDark: isDark,
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        });
      },
    );
  }

  Widget _buildThemeOptionTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
    required Color textColor,
    required Color subtextColor,
    required Color borderColor,
    required bool isDark,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.primary.withOpacity(0.12)
              : (isDark ? const Color(0xFF1E293B) : Colors.grey.shade100),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppColors.primary : borderColor,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected ? AppColors.primary : subtextColor,
              size: 24,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: isSelected ? AppColors.primary : textColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: subtextColor),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Icon(
                Icons.check_circle,
                color: AppColors.primary,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }

  void _openChangePasswordDialog(BuildContext context, bool isDark) {
    final currentPassCtrl = TextEditingController();
    final newPassCtrl = TextEditingController();
    final confirmPassCtrl = TextEditingController();

    final cardColor = isDark ? AppColors.cardBg : AppColorsLight.cardBg;
    final borderColor = isDark
        ? AppColors.cardBorder
        : AppColorsLight.cardBorder;
    final textColor = isDark ? Colors.white : AppColorsLight.textMain;
    final subtextColor = isDark
        ? const Color(0xFFd4d4d8)
        : AppColorsLight.textMuted;

    Get.dialog(
      Dialog(
        insetPadding: const EdgeInsets.symmetric(
          horizontal: 16.0,
          vertical: 24.0,
        ),
        backgroundColor: cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Container(
          width: MediaQuery.of(context).size.width,
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.lock_reset_rounded,
                      color: AppColors.primary,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('Change Password'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: textColor,
                          ),
                        ),
                        Text(
                          t('Update your rider account security password'),
                          style: TextStyle(fontSize: 11, color: subtextColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              TextField(
                controller: currentPassCtrl,
                obscureText: true,
                style: TextStyle(color: textColor, fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'Current Password',
                  prefixIcon: const Icon(Icons.lock_outline, size: 20),
                  labelStyle: TextStyle(color: subtextColor),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: newPassCtrl,
                obscureText: true,
                style: TextStyle(color: textColor, fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'New Password',
                  prefixIcon: const Icon(Icons.key_outlined, size: 20),
                  labelStyle: TextStyle(color: subtextColor),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: confirmPassCtrl,
                obscureText: true,
                style: TextStyle(color: textColor, fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'Confirm New Password',
                  prefixIcon: const Icon(Icons.check_circle_outline, size: 20),
                  labelStyle: TextStyle(color: subtextColor),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: borderColor),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(
                      color: AppColors.primary,
                      width: 2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Get.back(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        side: BorderSide(color: borderColor),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        t('Cancel'),
                        style: TextStyle(
                          color: subtextColor,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () async {
                        if (currentPassCtrl.text.isEmpty ||
                            newPassCtrl.text.isEmpty) {
                          Get.snackbar(
                            'Validation Error',
                            'Please fill in all password fields',
                            snackPosition: SnackPosition.BOTTOM,
                          );
                          return;
                        }
                        if (newPassCtrl.text != confirmPassCtrl.text) {
                          Get.snackbar(
                            'Validation Error',
                            'New passwords do not match',
                            snackPosition: SnackPosition.BOTTOM,
                          );
                          return;
                        }
                        if (newPassCtrl.text.length < 8) {
                          Get.snackbar(
                            'Validation Error',
                            'New password must be at least 8 characters long',
                            snackPosition: SnackPosition.BOTTOM,
                          );
                          return;
                        }
                        Get.back();
                        authController.changePassword(
                          currentPassCtrl.text,
                          newPassCtrl.text,
                        );
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 2,
                      ),
                      child: Text(
                        t('Update Password'),
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Renders a real-time reactive HUD banner alerting the rider to network offline/online status.
  Widget _buildNetworkStatusHud(BuildContext context, bool isDark) {
    return Obx(() {
      if (authController.isOffline.value) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFFD97706).withValues(alpha: 0.95),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t(
                    'Offline Mode Active — Deliveries will be encrypted & queued locally',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      if (authController.showReconnectedBanner.value) {
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xFF059669).withValues(alpha: 0.95),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(
                Icons.cloud_done_rounded,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  t(
                    'Internet restored — syncing queued deliveries with the server...',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      }

      return const SizedBox.shrink();
    });
  }

  /// Renders a fluid shimmer skeleton loading list for modern visual feedback.
  Widget _buildShimmerLoadingList(
    bool isDark,
    Color cardColor,
    Color borderColor,
  ) {
    final baseColor = isDark
        ? const Color(0xFF1B1B22)
        : const Color(0xFFE2E8F0);
    final highlightColor = isDark
        ? const Color(0xFF282834)
        : const Color(0xFFF8FAFC);

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      itemCount: 4,
      itemBuilder: (context, index) {
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: borderColor),
          ),
          child: Shimmer.fromColors(
            baseColor: baseColor,
            highlightColor: highlightColor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      width: 120,
                      height: 20,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    Container(
                      width: 75,
                      height: 22,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  height: 14,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: 180,
                  height: 12,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        height: 38,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
