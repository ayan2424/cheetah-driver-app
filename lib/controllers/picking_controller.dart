import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../services/api_service.dart';
import '../services/offline_sync_service.dart';
import '../utils/pick_item_logic.dart';
import '../controllers/auth_controller.dart';

/// [PickingController] coordinates Warehouse Management System (WMS) pick task assignments
/// and item-level fulfillment workflows for warehouse personnel.
///
/// Cheetah WMS Workflow:
/// 1. Task Ingestion: Pulls batch picking waves from `wms_get_pick_tasks.php` scoped to the authenticated picker.
/// 2. Bin / Shelf Guidance: Tasks contain structured location coordinates (Zone -> Aisle -> Shelf -> Bin).
/// 3. Item-Level Picking: Every line item is confirmed on its own via
///    `wms_pick_item.php` (full quantity, or a short pick with a
///    mandatory reason; an optional scanned code must match the item
///    barcode/SKU or shelf/bin code). A pick made offline is kept in
///    the encrypted queue under the picker's own account and syncs
///    automatically with its `client_event_id`.
/// 4. State Progression:
///    - `Pending`: Initial queue state after warehouse manager dispatch.
///    - `In Progress`: Picker is on the warehouse floor picking items.
///    - `Completed`: Only once every item is Picked/Short Picked (the
///      server rejects completion with unresolved items); the server
///      then transitions the linked sales order to `Prepared`.
class PickingController extends GetxController {
  final AuthController authController = Get.find<AuthController>();

  var isLoading = false.obs;
  var tasks = <Map<String, dynamic>>[].obs;
  var loadError = ''.obs;

  /// This picker's queued offline picks (encrypted queue), shown as
  /// resolved-but-sync-pending in the UI until the server confirms.
  var queuedPicks = <Map<String, dynamic>>[].obs;

  /// Item keys (`taskId:itemId`) with a pick submission in flight —
  /// the double-tap guard for the confirm buttons.
  var submittingItems = <String>[].obs;

  /// True while a Start/Complete request is in flight.
  var isUpdatingTask = false.obs;

  /// Stale-response guard (audit C-6) + double-tap guard (M-18).
  int _fetchSequence = 0;

  /// Invalidates any in-flight fetch (logout / rider change).
  void invalidatePendingFetch() {
    _fetchSequence++;
    isLoading.value = false;
    queuedPicks.clear();
  }

  @override
  void onInit() {
    super.onInit();
    OfflineSyncService.queueChanges.addListener(refreshQueuedPicks);
    refreshQueuedPicks();
    fetchTasks();
  }

  @override
  void onClose() {
    OfflineSyncService.queueChanges.removeListener(refreshQueuedPicks);
    super.onClose();
  }

  /// Reloads this picker's queued picks from the encrypted queue.
  /// Owner-filtered: another picker's queued picks are never shown,
  /// counted or synced under this session.
  void refreshQueuedPicks() {
    final email = authController.userEmail.value;
    if (email.isEmpty) {
      queuedPicks.clear();
      return;
    }
    queuedPicks.value = OfflineSyncService.queuedItems(
      ownerEmail: email,
      type: 'pick_item',
    ).map((item) => Map<String, dynamic>.from(item.payload)).toList();
  }

  /// Queued pick payloads for one task, keyed by item id.
  Map<int, Map<String, dynamic>> queuedPicksForTask(int taskId) {
    final result = <int, Map<String, dynamic>>{};
    for (final pick in queuedPicks) {
      if (pickInt(pick['task_id']) == taskId) {
        result[pickInt(pick['item_id'])] = pick;
      }
    }
    return result;
  }

  int queuedPickCountForTask(int taskId) => queuedPicksForTask(taskId).length;

  /// Item as the picker should see it: server state overlaid with a
  /// queued offline pick (resolved + sync-pending marker) when one
  /// exists for this task item.
  Map<String, dynamic> effectiveItem(int taskId, Map<String, dynamic> item) {
    final queued = queuedPicksForTask(taskId)[pickInt(item['id'])];
    if (queued == null || isResolvedPickStatus(item['status'])) return item;
    return applyQueuedPickToItem(item, queued);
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

    // Show this picker's queued offline picks even when the fetch
    // itself fails (still offline after login).
    refreshQueuedPicks();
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
      refreshQueuedPicks();
      // Internet is back (tasks just loaded): flush any queued picks.
      if (queuedPicks.isNotEmpty) {
        OfflineSyncService.syncPendingPods();
      }
    } else {
      loadError.value =
          res['error']?.toString() ??
          'Could not load pick tasks. Pull to retry.';
    }
  }

  /// Confirms one line item's picked quantity.
  ///
  /// Returns true when the pick is recorded — on the server, or in
  /// the encrypted offline queue when the network failed (progress
  /// is never lost). Returns false when validation or the server
  /// rejected it (e.g. wrong scan, short pick without a reason).
  Future<bool> pickItem({
    required int taskId,
    required Map<String, dynamic> item,
    required int quantityPicked,
    String? shortReason,
    String? scannedCode,
  }) async {
    final token = authController.userToken.value;
    final ownerEmail = authController.userEmail.value;
    final itemId = pickInt(item['id']);
    final quantityToPick = pickInt(item['quantity_to_pick']);
    if (token.isEmpty || itemId <= 0) return false;

    final validationError = validatePick(
      quantityToPick: quantityToPick,
      quantityPicked: quantityPicked,
      shortReason: shortReason,
    );
    if (validationError == 'short_reason_required' ||
        validationError == 'short_reason_invalid') {
      Get.snackbar(
        'Short pick',
        'Choose a reason for the short pick before confirming.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return false;
    }
    if (validationError != null) {
      Get.snackbar(
        'Error',
        'Picked quantity must be between 0 and $quantityToPick.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return false;
    }
    // A scanned code that does not belong to this item never submits.
    if (scannedCode != null &&
        scannedCode.isNotEmpty &&
        !scanMatchesPickItem(item, scannedCode)) {
      Get.snackbar(
        'Wrong scan',
        'This code does not match this item. Check the item and scan again.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
      return false;
    }

    final submitKey = '$taskId:$itemId';
    if (submittingItems.contains(submitKey)) return false;
    submittingItems.add(submitKey);
    // One event id for the online attempt AND the offline retry, so
    // a lost response cannot record the pick twice.
    final clientEventId = newClientEventId();
    final effectiveReason = quantityPicked < quantityToPick
        ? shortReason
        : null;

    Map<String, dynamic> res;
    try {
      res = await ApiService.pickItem(
        token: token,
        taskId: taskId,
        itemId: itemId,
        quantityPicked: quantityPicked,
        shortReason: effectiveReason,
        scannedCode: scannedCode,
        clientEventId: clientEventId,
      );
    } catch (_) {
      res = {'success': false, 'network_error': true, 'retryable': true};
    } finally {
      submittingItems.remove(submitKey);
    }

    final sameSession = token == authController.userToken.value;

    if (res['success'] == true) {
      // Session changed mid-flight: the server recorded the pick for
      // the previous picker; do not apply it to this session's UI.
      if (!sameSession) return true;
      _applyServerPickResult(taskId, itemId, res);
      Get.snackbar(
        quantityPicked < quantityToPick ? 'Short pick recorded' : 'Item picked',
        '${item['product_name'] ?? 'Item'} × $quantityPicked',
        snackPosition: SnackPosition.BOTTOM,
      );
      return true;
    }

    if (res['http_status'] == 401) {
      if (sameSession) await authController.handleSessionExpired();
      return false;
    }

    final networkFailed =
        res['network_error'] == true ||
        res['http_status'] == null ||
        (res['retryable'] == true && pickInt(res['http_status']) >= 500);
    if (networkFailed) {
      // Offline: keep the progress in the encrypted queue under the
      // picker who captured it (even if the session just changed),
      // and sync automatically when internet returns.
      await OfflineSyncService.savePickToQueue(
        buildQueuedPickPayload(
          ownerEmail: ownerEmail,
          taskId: taskId,
          itemId: itemId,
          quantityToPick: quantityToPick,
          quantityPicked: quantityPicked,
          shortReason: effectiveReason,
          scannedCode: scannedCode,
          productName: item['product_name']?.toString(),
          clientEventId: clientEventId,
        ),
      );
      if (sameSession) {
        refreshQueuedPicks();
        Get.snackbar(
          'Saved offline',
          'Pick saved offline. It will sync when internet returns.',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
      return true;
    }

    if (!sameSession) return false;
    if (res['error_code'] == 'wrong_scan') {
      Get.snackbar(
        'Wrong scan',
        res['error']?.toString() ??
            'This code does not match this item. Check the item and scan again.',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
      );
    } else {
      Get.snackbar(
        'Error',
        res['error']?.toString() ?? 'Could not record this pick. Please retry.',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
    return false;
  }

  /// Merges the server's updated item + task progress into local state.
  void _applyServerPickResult(
    int taskId,
    int itemId,
    Map<String, dynamic> res,
  ) {
    final updatedTasks = tasks.map((task) {
      if (pickInt(task['id']) != taskId) return task;
      final copy = Map<String, dynamic>.from(task);
      final serverItem = res['item'];
      final items = pickTaskItems(copy).map((item) {
        if (pickInt(item['id']) != itemId) return item;
        if (serverItem is Map) {
          return {...item, ...Map<String, dynamic>.from(serverItem)};
        }
        return item;
      }).toList();
      copy['items'] = items;
      final progress = res['task_progress'];
      if (progress is Map) {
        copy['progress'] = Map<String, dynamic>.from(progress);
      }
      return copy;
    }).toList();
    tasks.value = updatedTasks;
  }

  /// Advances pick task lifecycle state (e.g. 'In Progress' or 'Completed').
  ///
  /// Completing is refused locally while items are unresolved or
  /// queued picks for the task have not synced yet (the server would
  /// answer 422 items_unresolved); the UI disables the button and
  /// shows how many items are left.
  Future<void> updateTaskStatus(int taskId, String status) async {
    final token = authController.userToken.value;
    if (token.isEmpty || isUpdatingTask.value) return;

    if (status == 'Completed') {
      final task = tasks.firstWhereOrNull((t) => pickInt(t['id']) == taskId);
      if (task != null) {
        final queuedIds = queuedPicksForTask(taskId).keys.toSet();
        if (!canCompletePickTask(task, queuedItemIds: queuedIds)) {
          final progress = pickTaskProgress(task, queuedItemIds: queuedIds);
          Get.snackbar(
            'Not ready to complete',
            '${progress.remaining} items left to pick in this task.',
            snackPosition: SnackPosition.BOTTOM,
          );
          return;
        }
        if (queuedIds.isNotEmpty) {
          Get.snackbar(
            'Sync pending',
            'Waiting for queued picks to sync before completing.',
            snackPosition: SnackPosition.BOTTOM,
          );
          OfflineSyncService.syncPendingPods();
          return;
        }
      }
    }

    isUpdatingTask.value = true;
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
      isUpdatingTask.value = false;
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
    } else if (res['error_code'] == 'items_unresolved' ||
        pickInt(res['http_status']) == 422) {
      Get.snackbar(
        'Not ready to complete',
        res['error']?.toString() ??
            'Some items in this task are not picked yet.',
        snackPosition: SnackPosition.BOTTOM,
      );
      fetchTasks();
    } else {
      Get.snackbar('Error', res['error'] ?? 'Failed to update WMS task');
    }
  }
}
