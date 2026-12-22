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
  
  @override
  void onInit() {
    super.onInit();
    fetchTasks();
  }

  /// Synchronizes assigned warehouse picking waves from the Cheetah WMS backend.
  Future<void> fetchTasks() async {
    final token = authController.userToken.value;
    if (token.isEmpty) return;
    
    isLoading.value = true;
    loadError.value = '';
    final res = await ApiService.fetchPickTasks(token);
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
    if (token.isEmpty) return;
    
    Get.dialog(
      const Center(child: CircularProgressIndicator()),
      barrierDismissible: false,
    );
    
    final res = await ApiService.updatePickTaskStatus(
      token: token,
      taskId: taskId,
      status: status,
    );
    
    if (Get.isDialogOpen == true) Get.back();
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
