import 'package:get/get.dart';
import '../services/api_service.dart';
import 'auth_controller.dart';

/// [WalletController] manages courier delivery earnings, pending commissions, and payout history.
///
/// Logistics Accounting Context:
/// - Courier riders earn per-parcel delivery commissions configured in the Cheetah central system settings.
/// - When a parcel transitions to 'Delivered', the driver's commission is credited to `pending_balance`.
/// - Branch accountants issue payouts from the web admin portal, moving funds from pending to `total_paid`.
/// - Scoping Rule: Warehouse pickers work on hourly/shift wages and do not have individual COD/commission wallets.
class WalletController extends GetxController {
  var isLoading = false.obs;
  var pendingBalance = 0.0.obs;
  var totalEarned = 0.0.obs;
  var totalPaid = 0.0.obs;
  var history = [].obs;
  var loadError = ''.obs;
  var commissionRate = RxnDouble();
  var currencyCode = ''.obs;

  final AuthController authController = Get.find<AuthController>();

  /// Stale-response guard (audit C-6): only the newest fetch for the
  /// current session may apply its result.
  int _fetchSequence = 0;

  /// Invalidates any in-flight fetch (logout / rider change).
  void invalidatePendingFetch() {
    _fetchSequence++;
    isLoading.value = false;
  }

  @override
  void onInit() {
    super.onInit();
    fetchWallet();
  }

  /// Synchronizes courier commission balances and disbursement transaction history.
  Future<void> fetchWallet() async {
    // Only drivers have delivery commissions / wallets; pickers are exempt
    if (authController.userRole.value == 'picker') {
      invalidatePendingFetch();
      return;
    }

    final token = authController.userToken.value;
    if (token.isEmpty) {
      invalidatePendingFetch();
      return;
    }

    final sequence = ++_fetchSequence;
    isLoading.value = true;
    loadError.value = '';
    final res = await ApiService.fetchDriverWallet(token: token);
    // A slow response for a previous rider/session must never
    // overwrite the current rider's wallet (audit C-6).
    if (sequence != _fetchSequence || token != authController.userToken.value) {
      return;
    }
    if (res['http_status'] == 401) {
      isLoading.value = false;
      await authController.handleSessionExpired();
      return;
    }

    if (res['success'] == true && res['wallet'] is Map) {
      final w = res['wallet'] as Map;
      pendingBalance.value = (w['pending_balance'] is num)
          ? (w['pending_balance'] as num).toDouble()
          : (double.tryParse(w['pending_balance']?.toString() ?? '0') ?? 0.0);
      totalEarned.value = (w['total_earned'] is num)
          ? (w['total_earned'] as num).toDouble()
          : (double.tryParse(w['total_earned']?.toString() ?? '0') ?? 0.0);
      totalPaid.value = (w['total_paid'] is num)
          ? (w['total_paid'] as num).toDouble()
          : (double.tryParse(w['total_paid']?.toString() ?? '0') ?? 0.0);
      commissionRate.value = (w['commission_rate'] is num)
          ? (w['commission_rate'] as num).toDouble()
          : double.tryParse(w['commission_rate']?.toString() ?? '');
      currencyCode.value = w['currency_code']?.toString() ?? '';
      final rawHistory = w['history'];
      history.value = rawHistory is List
          ? rawHistory.whereType<Map>().toList()
          : [];
    } else {
      // Error state must not look like an empty wallet.
      loadError.value =
          res['error']?.toString() ?? 'Could not load wallet. Pull to retry.';
    }

    isLoading.value = false;
  }
}
