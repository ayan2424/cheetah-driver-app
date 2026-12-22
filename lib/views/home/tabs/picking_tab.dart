import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../controllers/auth_controller.dart';
import '../../../controllers/picking_controller.dart';
import '../../../utils/app_translations.dart';
import '../../../utils/constants.dart';

/// [PickingTab] renders active Warehouse Management System (WMS) batch pick tasks for warehouse personnel.
///
/// Warehouse Fulfillment Flow:
/// - Ingests sales orders requiring physical stock gathering from warehouse bin locations.
/// - Enables status progression: 'Pending' -> 'In Progress' (traversing aisles) -> 'Completed' (packed & ready).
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
      if (controller.isLoading.value && controller.tasks.isEmpty) {
        return const Center(child: CircularProgressIndicator(color: AppColors.primary));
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
                    Icon(Icons.inbox, size: 52, color: Get.isDarkMode ? Colors.white54 : Colors.black54),
                    const SizedBox(height: 12),
                    Text(
                      'No assigned pick tasks.'.localize(lang),
                      style: TextStyle(color: Get.isDarkMode ? Colors.white54 : Colors.black54),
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

  Future<void> _confirmComplete(Map<String, dynamic> task) async {
    final confirmed = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('Complete pick task?'),
        content: const Text(
          'All items will be marked picked in full and the order moves '
          'to Prepared. This cannot be undone from the app.',
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(result: false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Get.back(result: true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green,
              foregroundColor: Colors.white,
            ),
            child: const Text('Complete Task'),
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

  /// Line items with bin guidance exactly as the WMS sends them
  /// (product, SKU/barcode, quantity, Zone/Aisle/Shelf/Bin label).
  List<Widget> _buildItemRows(Map<String, dynamic> task, bool isDark) {
    final rawItems = task['items'];
    if (rawItems is! List || rawItems.isEmpty) return const [];
    final muted = isDark ? Colors.white54 : Colors.black54;
    return [
      const SizedBox(height: 12),
      const Divider(height: 1),
      const SizedBox(height: 8),
      for (final raw in rawItems.whereType<Map>())
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.inventory_2_outlined,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${raw['product_name'] ?? 'Item'} '
                      '× ${raw['quantity_to_pick'] ?? ''}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    if ((raw['sku'] ?? '').toString().isNotEmpty ||
                        (raw['product_barcode'] ?? '').toString().isNotEmpty)
                      Text(
                        [
                          if ((raw['sku'] ?? '').toString().isNotEmpty)
                            'SKU: ${raw['sku']}',
                          if ((raw['product_barcode'] ?? '')
                              .toString()
                              .isNotEmpty)
                            'Barcode: ${raw['product_barcode']}',
                        ].join('  ·  '),
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    if ((raw['location_label'] ?? '').toString().isNotEmpty)
                      Text(
                        '${raw['location_label']}',
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              if ((raw['status'] ?? '').toString().isNotEmpty)
                Text(
                  '${raw['status']}',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
            ],
          ),
        ),
    ];
  }

  Widget _buildTaskCard(Map<String, dynamic> task, String lang) {
    final bool isDark = Get.isDarkMode;
    final cardColor = isDark ? AppColors.cardBg : AppColorsLight.cardBg;
    final borderColor = isDark ? AppColors.cardBorder : AppColorsLight.cardBorder;
    final String rawStatus = task['status'] ?? 'Pending';
    final String localizedStatus = rawStatus.localize(lang);
    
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
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.primary),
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
                        : (rawStatus == 'In Progress' ? Colors.orange : (isDark ? Colors.white70 : Colors.black87)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${'Order'.localize(lang)}: ${task['order_number']}',
            style: TextStyle(color: isDark ? Colors.white : Colors.black87),
          ),
          Text(
            '${'Store'.localize(lang)}: ${task['store_name']}',
            style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 13),
          ),
          if (task['warehouse_name'] != null)
            Text(
              '${task['warehouse_name']}',
              style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 13),
            ),
          ..._buildItemRows(task, isDark),
          const SizedBox(height: 16),
          if (rawStatus == 'Pending' || rawStatus == 'Assigned')
            ElevatedButton(
              onPressed: () => _updateTask(task, 'In Progress'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('Start Picking'.localize(lang)),
            )
          else if (rawStatus == 'In Progress')
            ElevatedButton(
              onPressed: () => _confirmComplete(task),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('Complete Task'.localize(lang)),
            ),
        ],
      ),
    );
  }
}
