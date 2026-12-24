import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../services/api_service.dart';
import '../controllers/auth_controller.dart';

/// [PickingController] coordinates Warehouse Management System (WMS) pick task assignments
/// and item fulfillment workflows for warehouse personnel.
///
/// Cheetah WMS Workflow:
/// 1. Task Ingestion: Pulls batch picking waves from `wms_get_pick_tasks.php` scoped to the authenticated picker.
/// 2. Bin / Shelf Guidance: Tasks contain structured location coordinates (Zone -> Aisle -> Shelf -> Bin).
/// 3. State Progression:
///    - `Pending`: Initial queue state after warehouse manager dispatch.
///    - `In Progress`: Picker is on the warehouse floor scanning SKU barcodes.
///    - `Completed`: All line items picked; server automatically transitions linked sales order to `Prepared`.
class PickingController extends GetxController {
  final AuthController authController = Get.find<AuthController>();

  var isLoading = false.obs;
  var tasks = <Map<String, dynamic>>[].obs;
  var loadError = ''.obs;

  /// Stale-response guard (audit C-6) + double-tap guard (M-18).
  int _fetchSequence = 0;
  bool _isUpdatingTask = false;

  /// Invalidates any in-flight fetch (logout / rider change).
  void invalidatePendingFetch() {
    _fetchSequence++;
    isLoading.value = false;
  }

  @override
  void onInit() {
    super.onInit();
    fetchTasks();
  }

  /// Synchronizes assigned warehouse picking waves from the Cheetah WMS backend.
  Future<void> fetchTasks() async {
    final token = authController.userToken.value;
    // Pick tasks belong to pickers only; never call the WMS endpoint
    // for a driver session (audit M-18).
    if (token.isEmpty || authController.userRole.value != 'picker') {
      invalidatePendingFetch();
      return;
    }

    final sequence = ++_fetchSequence;
    isLoading.value = true;
    loadError.value = '';
    final res = await ApiService.fetchPickTasks(token);
    // A slow response for a previous picker must never overwrite
    // the current picker's tasks (audit C-6).
    if (sequence != _fetchSequence || token != authController.userToken.value) {
      return;
    }
    isLoading.value = false;

    if (res['http_status'] == 401) {
      await authController.handleSessionExpired();
      return;
    }
    if (res['success'] == true) {
      final raw = res['tasks'];
      tasks.value = raw is List
          ? raw
                .whereType<Map>()
                .map((t) => Map<String, dynamic>.from(t))
                .toList()
          : <Map<String, dynamic>>[];
    } else {
      loadError.value =
          res['error']?.toString() ??
          'Could not load pick tasks. Pull to retry.';
    }
  }

  /// Advances pick task lifecycle state (e.g. 'In Progress' or 'Completed').
  Future<void> updateTaskStatus(int taskId, String status) async {
    final token = authController.userToken.value;
    if (token.isEmpty || _isUpdatingTask) return;
    _isUpdatingTask = true;

    Get.dialog(
      const Center(child: CircularProgressIndicator()),
      barrierDismissible: false,
    );

    Map<String, dynamic> res;
    try {
      res = await ApiService.updatePickTaskStatus(
        token: token,
        taskId: taskId,
        status: status,
      );
    } catch (_) {
      res = {'success': false, 'error': 'Failed to update WMS task'};
    } finally {
      _isUpdatingTask = false;
      if (Get.isDialogOpen == true) Get.back();
    }
    // Session changed while updating: do not act on the old
    // picker's result (snackbar / 401 / refresh) under the new one.
    if (token != authController.userToken.value) return;
    if (res['http_status'] == 401) {
      await authController.handleSessionExpired();
      return;
    }

    if (res['success'] == true) {
      Get.snackbar('Success', 'WMS Task updated to $status');
      fetchTasks();
    } else {
      Get.snackbar('Error', res['error'] ?? 'Failed to update WMS task');
    }
  }
}
