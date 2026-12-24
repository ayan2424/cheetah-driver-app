import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../controllers/auth_controller.dart';
import '../../../controllers/picking_controller.dart';
import '../../../services/offline_sync_service.dart';
import '../../../utils/app_translations.dart';
import '../../../utils/constants.dart';
import '../../../utils/pick_item_logic.dart';
import '../qr_scanner_view.dart';

/// [PickingTab] renders active Warehouse Management System (WMS) batch pick tasks for warehouse personnel.
///
/// Warehouse Fulfillment Flow:
/// - Ingests sales orders requiring physical stock gathering from warehouse bin locations.
/// - Item-level picking: each line item is confirmed separately with
///   its picked quantity (scan the product/SKU/shelf/bin code to
///   verify, or confirm manually); a short quantity needs a reason.
///   Picks made offline stay in the encrypted queue, shown as
///   sync-pending, and sync automatically when internet returns.
/// - Enables status progression: 'Pending' -> 'In Progress' (traversing aisles) -> 'Completed' (packed & ready).
///   Complete unlocks only when every item is Picked/Short Picked and
///   no queued pick for the task is still waiting to sync.
/// - Once marked 'Completed', the Cheetah backend flags the order as 'Prepared' for courier dispatch manifest creation.
class PickingTab extends StatelessWidget {
  final PickingController controller = Get.put(PickingController());
  final AuthController authController = Get.find<AuthController>();

  PickingTab({super.key});

  String t(String text) => text.localize(authController.selectedLanguage.value);

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final lang = authController.selectedLanguage.value;
      // Touch the queued-picks observable so the banner/cards rebuild
      // when offline picks queue or finish syncing.
      final queuedCount = controller.queuedPicks.length;
      if (controller.isLoading.value && controller.tasks.isEmpty) {
        return const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        );
      }

      return RefreshIndicator(
        onRefresh: () => controller.fetchTasks(),
        color: AppColors.primary,
        child: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            Text(
              'Warehouse Pick Tasks'.localize(lang),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Get.isDarkMode ? Colors.white : AppColorsLight.textMain,
              ),
            ),
            if (queuedCount > 0) ...[
              const SizedBox(height: 12),
              _buildQueuedPicksBanner(lang),
            ],
            const SizedBox(height: 16),
            if (controller.loadError.value.isNotEmpty &&
                controller.tasks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    const Icon(
                      Icons.cloud_off_rounded,
                      size: 52,
                      color: Colors.redAccent,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      controller.loadError.value,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ],
                ),
              )
            else if (controller.tasks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Column(
                  children: [
                    Icon(
                      Icons.inbox,
                      size: 52,
                      color: Get.isDarkMode ? Colors.white54 : Colors.black54,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No assigned pick tasks.'.localize(lang),
                      style: TextStyle(
                        color: Get.isDarkMode ? Colors.white54 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              )
            else
              ...controller.tasks.map((task) => _buildTaskCard(task, lang)),
          ],
        ),
      );
    });
  }

  /// Queued offline picks: count, manual sync, and — for a pick the
  /// server definitively rejected — the error with Retry/Discard.
  /// Owner-filtered inside the service: another picker's queued
  /// picks are never shown or discardable here.
  Widget _buildQueuedPicksBanner(String lang) {
    final items = OfflineSyncService.queuedItems(
      ownerEmail: authController.userEmail.value,
      type: 'pick_item',
    );
    if (items.isEmpty) return const SizedBox.shrink();
    final isDark = Get.isDarkMode;
    QueuedPodItem? failed;
    for (final item in items) {
      if (item.isFailed) {
        failed = item;
        break;
      }
    }
    final failedItem = failed;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: (failedItem != null ? Colors.redAccent : AppColors.accentGold)
            .withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (failedItem != null ? Colors.redAccent : AppColors.accentGold)
              .withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                failedItem != null ? Icons.error_outline : Icons.cloud_off,
                size: 18,
                color: failedItem != null
                    ? Colors.redAccent
                    : (isDark ? AppColors.accentGold : const Color(0xFF92400E)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${items.length} ${'picks waiting to sync'.localize(lang)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: failedItem != null
                        ? Colors.redAccent
                        : (isDark
                              ? AppColors.accentGold
                              : const Color(0xFF92400E)),
                  ),
                ),
              ),
              TextButton(
                onPressed: () => OfflineSyncService.syncPendingPods(),
                child: Text(
                  'Sync now'.localize(lang),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
          if (failedItem != null) ...[
            const SizedBox(height: 4),
            Text(
              failedItem.lastSyncError ??
                  'A queued pick could not be sent to the server.',
              style: const TextStyle(fontSize: 12, color: Colors.redAccent),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => OfflineSyncService.retryFailedItems(),
                  child: Text(
                    'Retry'.localize(lang),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _confirmDiscardQueuedPick(failedItem, lang),
                  child: Text(
                    'Discard'.localize(lang),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.redAccent,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmDiscardQueuedPick(
    QueuedPodItem item,
    String lang,
  ) async {
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: Text('Discard queued pick?'.localize(lang)),
        content: Text(
          'This queued pick will be deleted from the device and never '
                  'sent to the server. Only discard if dispatch told you to.'
              .localize(lang),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Keep'.localize(lang)),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            child: Text('Discard'.localize(lang)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await OfflineSyncService.discardItem(item.key);
      controller.refreshQueuedPicks();
      controller.fetchTasks();
    }
  }

  Future<void> _confirmComplete(Map<String, dynamic> task, String lang) async {
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: Text('Complete pick task?'.localize(lang)),
        content: Text(
          'All items are resolved. Completing moves the order to '
                  'Prepared. This cannot be undone from the app.'
              .localize(lang),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: Text('Cancel'.localize(lang)),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
            ),
            child: Text('Complete Task'.localize(lang)),
          ),
        ],
      ),
    );
    if (confirmed == true) _updateTask(task, 'Completed');
  }

  void _updateTask(Map<String, dynamic> task, String status) {
    final id = int.tryParse(task['id'].toString());
    if (id == null) {
      Get.snackbar('Error', 'This task has an invalid ID. Pull to refresh.');
      return;
    }
    controller.updateTaskStatus(id, status);
  }

  Widget _buildTaskCard(Map<String, dynamic> task, String lang) {
    final bool isDark = Get.isDarkMode;
    final cardColor = isDark ? AppColors.cardBg : AppColorsLight.cardBg;
    final borderColor = isDark
        ? AppColors.cardBorder
        : AppColorsLight.cardBorder;
    final String rawStatus = (task['status'] ?? 'Pending').toString();
    final String localizedStatus = rawStatus.localize(lang);
    final taskId = pickInt(task['id']);
    final queuedIds = controller.queuedPicksForTask(taskId).keys.toSet();
    final progress = pickTaskProgress(task, queuedItemIds: queuedIds);
    final items = pickTaskItems(task);
    final interactive = rawStatus == 'In Progress';
    final allResolved = progress.total > 0 && progress.remaining == 0;
    final queuedForTask = queuedIds.length;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
              Text(
                '${'Task'.localize(lang)} #${task['id']}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: AppColors.primary,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: rawStatus == 'Completed'
                      ? Colors.green.withValues(alpha: 0.2)
                      : (rawStatus == 'In Progress'
                            ? Colors.orange.withValues(alpha: 0.2)
                            : Colors.grey.withValues(alpha: 0.2)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  localizedStatus,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: rawStatus == 'Completed'
                        ? Colors.green
                        : (rawStatus == 'In Progress'
                              ? Colors.orange
                              : (isDark ? Colors.white70 : Colors.black87)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${'Order'.localize(lang)}: ${task['order_number'] ?? ''}',
            style: TextStyle(color: isDark ? Colors.white : Colors.black87),
          ),
          Text(
            '${'Store'.localize(lang)}: ${task['store_name'] ?? ''}',
            style: TextStyle(
              color: isDark ? Colors.white54 : Colors.black54,
              fontSize: 13,
            ),
          ),
          if (task['warehouse_name'] != null)
            Text(
              '${task['warehouse_name']}',
              style: TextStyle(
                color: isDark ? Colors.white54 : Colors.black54,
                fontSize: 13,
              ),
            ),
          if (progress.total > 0) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${progress.resolved}/${progress.total} '
                  '${'items picked'.localize(lang)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: allResolved
                        ? Colors.green
                        : (isDark ? Colors.white : Colors.black87),
                  ),
                ),
                if (queuedForTask > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.sync,
                        size: 14,
                        color: AppColors.accentGold,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$queuedForTask ${'Sync pending'.localize(lang)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accentGold,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress.total == 0
                    ? 0
                    : progress.resolved / progress.total,
                minHeight: 8,
                backgroundColor: borderColor,
                valueColor: AlwaysStoppedAnimation<Color>(
                  allResolved ? Colors.green : AppColors.primary,
                ),
              ),
            ),
          ],
          if (items.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 4),
            for (final item in items)
              _PickItemRow(
                // New state once the item resolves (or queues offline)
                // so stepper/reason selections never leak across items.
                key: ValueKey(
                  '$taskId-${item['id']}-'
                  '${controller.effectiveItem(taskId, item)['status']}-'
                  '${controller.effectiveItem(taskId, item)['sync_pending']}',
                ),
                controller: controller,
                taskId: taskId,
                item: controller.effectiveItem(taskId, item),
                interactive: interactive,
                lang: lang,
              ),
          ],
          const SizedBox(height: 16),
          if (rawStatus == 'Pending' || rawStatus == 'Assigned')
            Obx(
              () => ElevatedButton(
                onPressed: controller.isUpdatingTask.value
                    ? null
                    : () => _updateTask(task, 'In Progress'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text('Start Picking'.localize(lang)),
              ),
            )
          else if (rawStatus == 'In Progress') ...[
            Obx(
              () => ElevatedButton(
                // Complete only when every item is resolved AND its
                // pick has reached the server (queued picks would
                // make the server answer items_unresolved).
                onPressed:
                    allResolved &&
                        queuedForTask == 0 &&
                        !controller.isUpdatingTask.value
                    ? () => _confirmComplete(task, lang)
                    : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: isDark
                      ? Colors.white12
                      : Colors.black12,
                  disabledForegroundColor: isDark
                      ? Colors.white54
                      : Colors.black45,
                  minimumSize: const Size(double.infinity, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text('Complete Task'.localize(lang)),
              ),
            ),
            if (!allResolved)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${progress.remaining} '
                  '${'items left to pick'.localize(lang)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white54 : Colors.black54,
                  ),
                ),
              )
            else if (queuedForTask > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Waiting for queued picks to sync before completing.'
                      .localize(lang),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.accentGold,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// One line item: guidance (name, SKU/barcode, location), then either
/// the resolved state or the interactive pick controls (quantity
/// stepper, scan-to-verify, short-pick reason, confirm).
class _PickItemRow extends StatefulWidget {
  final PickingController controller;
  final int taskId;
  final Map<String, dynamic> item;
  final bool interactive;
  final String lang;

  const _PickItemRow({
    super.key,
    required this.controller,
    required this.taskId,
    required this.item,
    required this.interactive,
    required this.lang,
  });

  @override
  State<_PickItemRow> createState() => _PickItemRowState();
}

class _PickItemRowState extends State<_PickItemRow> {
  late int _quantity;
  String? _shortReason;
  String? _scannedCode;
  bool _scanMatched = false;

  int get _quantityToPick => pickInt(widget.item['quantity_to_pick']);
  bool get _isShort => _quantity < _quantityToPick;
  String t(String text) => text.localize(widget.lang);

  @override
  void initState() {
    super.initState();
    // Start at the full quantity: the common case is one tap on
    // Confirm; step down only when stock is actually short.
    _quantity = _quantityToPick;
  }

  String get _locationLabel {
    final label = (widget.item['location_label'] ?? '').toString().trim();
    if (label.isNotEmpty) return label;
    final parts = <String>[];
    void addPart(String labelKey, dynamic value) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty) parts.add('${labelKey.localize(widget.lang)} $text');
    }

    addPart('Zone', widget.item['zone_name']);
    addPart('Aisle', widget.item['aisle_name']);
    addPart('Shelf', widget.item['shelf_name']);
    addPart('Bin', widget.item['bin_name']);
    return parts.join(' · ');
  }

  Future<void> _scan() async {
    final code = await Get.to<String>(
      () => const QrScannerView(
        title: 'Scan Item Barcode',
        hint: 'Align item barcode, SKU or bin code within frame',
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    if (scanMatchesPickItem(widget.item, code)) {
      setState(() {
        _scannedCode = code.trim();
        _scanMatched = true;
      });
      Get.snackbar(
        t('Scan matched'),
        '${widget.item['product_name'] ?? 'Item'}',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
        duration: const Duration(seconds: 2),
      );
    } else {
      // Wrong item/bin: clear warning, nothing is submitted and the
      // wrong code is never attached to this pick.
      setState(() {
        _scannedCode = null;
        _scanMatched = false;
      });
      await Get.dialog<void>(
        AlertDialog(
          icon: const Icon(
            Icons.warning_amber_rounded,
            color: Colors.redAccent,
            size: 36,
          ),
          title: Text(t('Wrong scan')),
          content: Text(
            t(
              'This code does not match this item. '
              'Check the item and scan again.',
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Get.back(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _confirm() async {
    if (_isShort && !isValidShortReason(_shortReason)) {
      Get.snackbar(
        t('Short pick'),
        t('Choose a reason for the short pick before confirming.'),
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    await widget.controller.pickItem(
      taskId: widget.taskId,
      item: widget.item,
      quantityPicked: _quantity,
      shortReason: _isShort ? _shortReason : null,
      scannedCode: _scanMatched ? _scannedCode : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Get.isDarkMode;
    final muted = isDark ? Colors.white54 : Colors.black54;
    final item = widget.item;
    final status = (item['status'] ?? 'Pending').toString();
    final resolved = isResolvedPickStatus(status);
    final syncPending = item['sync_pending'] == true;
    final syncFailed = item['sync_failed'] == true;
    final isShortPicked = status.toLowerCase() == 'short picked';
    final resolvedColor = isShortPicked ? Colors.orange : Colors.green;
    final sku = (item['sku'] ?? '').toString();
    final barcode = (item['product_barcode'] ?? '').toString();
    final location = _locationLabel;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: resolved
            ? resolvedColor.withValues(alpha: isDark ? 0.10 : 0.08)
            : (isDark
                  ? Colors.white.withValues(alpha: 0.03)
                  : Colors.black.withValues(alpha: 0.02)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: resolved
              ? resolvedColor.withValues(alpha: 0.45)
              : (isDark ? AppColors.cardBorder : AppColorsLight.cardBorder),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                resolved
                    ? (isShortPicked
                          ? Icons.warning_amber_rounded
                          : Icons.check_circle)
                    : Icons.inventory_2_outlined,
                size: 20,
                color: resolved ? resolvedColor : AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item['product_name'] ?? 'Item'}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    if (sku.isNotEmpty || barcode.isNotEmpty)
                      Text(
                        [
                          if (sku.isNotEmpty) 'SKU: $sku',
                          if (barcode.isNotEmpty) 'Barcode: $barcode',
                        ].join('  ·  '),
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    if (location.isNotEmpty)
                      Text(
                        location,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    Text(
                      '${t('Need')}: $_quantityToPick'
                      '${resolved ? '  ·  ${t('Picked')}: ${pickInt(item['quantity_picked'])}' : ''}',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              if (resolved)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: resolvedColor.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status.localize(widget.lang),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: resolvedColor,
                    ),
                  ),
                ),
            ],
          ),
          if (resolved &&
              isShortPicked &&
              (item['short_reason'] ?? '').toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 28),
              child: Text(
                '${t('Reason')}: '
                '${pickShortReasonLabel(item['short_reason'].toString()).localize(widget.lang)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Colors.orange,
                ),
              ),
            ),
          if (resolved && syncPending)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 28),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    syncFailed ? Icons.error_outline : Icons.sync,
                    size: 14,
                    color: syncFailed ? Colors.redAccent : AppColors.accentGold,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    t('Sync pending'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: syncFailed
                          ? Colors.redAccent
                          : AppColors.accentGold,
                    ),
                  ),
                ],
              ),
            ),
          if (!resolved && widget.interactive) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  '${t('Picked qty')}:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : Colors.black87,
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: isDark
                          ? AppColors.cardBorder
                          : AppColorsLight.cardBorder,
                    ),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.remove, size: 18),
                        visualDensity: VisualDensity.compact,
                        onPressed: _quantity > 0
                            ? () => setState(() => _quantity--)
                            : null,
                      ),
                      Text(
                        '$_quantity / $_quantityToPick',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add, size: 18),
                        visualDensity: VisualDensity.compact,
                        onPressed: _quantity < _quantityToPick
                            ? () => setState(() => _quantity++)
                            : null,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                OutlinedButton.icon(
                  onPressed: _scan,
                  icon: Icon(
                    _scanMatched ? Icons.check_circle : Icons.qr_code_scanner,
                    size: 18,
                    color: _scanMatched ? Colors.green : AppColors.primary,
                  ),
                  label: Text(
                    _scanMatched ? t('Scan matched') : t('Scan'),
                    style: TextStyle(
                      color: _scanMatched ? Colors.green : AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: _scanMatched ? Colors.green : AppColors.primary,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
              ],
            ),
            if (_isShort) ...[
              const SizedBox(height: 10),
              Text(
                t('Why is it short?'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final reason in pickShortReasons)
                    ChoiceChip(
                      label: Text(
                        pickShortReasonLabel(reason).localize(widget.lang),
                      ),
                      selected: _shortReason == reason,
                      onSelected: (_) => setState(() => _shortReason = reason),
                      selectedColor: AppColors.primary.withValues(alpha: 0.2),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _shortReason == reason
                            ? AppColors.primary
                            : (isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                ],
              ),
              if (!isValidShortReason(_shortReason))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    t('Choose a reason for the short pick before confirming.'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Colors.orange,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Obx(() {
              // RxList.contains reads through the reactive value, so
              // this Obx rebuilds when a submission starts/finishes.
              final submitting = widget.controller.submittingItems.contains(
                '${widget.taskId}:${item['id']}',
              );
              final canConfirm =
                  !submitting &&
                  (!_isShort || isValidShortReason(_shortReason));
              return ElevatedButton(
                onPressed: canConfirm ? _confirm : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isShort ? Colors.orange : Colors.green,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: isDark
                      ? Colors.white12
                      : Colors.black12,
                  disabledForegroundColor: isDark
                      ? Colors.white54
                      : Colors.black45,
                  minimumSize: const Size(double.infinity, 42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        _isShort ? t('Confirm Short Pick') : t('Confirm Pick'),
                      ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
