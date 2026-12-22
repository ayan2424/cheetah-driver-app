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

  @override
  void onInit() {
    super.onInit();
    fetchWallet();
  }

  /// Synchronizes courier commission balances and disbursement transaction history.
  Future<void> fetchWallet() async {
    // Only drivers have delivery commissions / wallets; pickers are exempt
    if (authController.userRole.value == 'picker') {
      isLoading.value = false;
      return;
    }

    final token = authController.userToken.value;
    if (token.isEmpty) {
      isLoading.value = false;
      return;
    }

    isLoading.value = true;
    loadError.value = '';
    final res = await ApiService.fetchDriverWallet(token: token);
    if (res['http_status'] == 401) {
      isLoading.value = false;
      await authController.handleSessionExpired();
      return;
    }

    if (res['success'] == true && res['wallet'] != null) {
      final w = res['wallet'];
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
