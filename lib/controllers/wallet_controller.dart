import 'package:get/get.dart';
import '../services/api_service.dart';
import '../models/driver_wallet.dart';
import 'auth_controller.dart';

/// [WalletController] manages courier delivery earnings, pending commissions, and payout history.
///
/// Administrators record payments made outside the app. Pickers have no commission wallet.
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

    final wallet = DriverWallet.parse(res['wallet']);
    if (res['success'] == true && wallet != null) {
      pendingBalance.value = wallet.pending;
      totalEarned.value = wallet.earned;
      totalPaid.value = wallet.paid;
      commissionRate.value = wallet.rate;
      currencyCode.value = 'USD';
      history.value = wallet.history;
    } else {
      // Error state must not look like an empty wallet.
      final message = res['error']?.toString().trim() ?? '';
      loadError.value = message.isEmpty
          ? 'Could not verify commission balances. Pull to retry.'
          : message;
    }

    isLoading.value = false;
  }
}
