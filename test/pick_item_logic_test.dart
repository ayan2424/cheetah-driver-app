import 'package:cheetah_driver_app/utils/pick_item_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('scan match', () {
    final item = {
      'id': 7,
      'product_name': 'Widget',
      'sku': 'SKU-100',
      'product_barcode': '8901234567890',
      'shelf_barcode': 'SHELF-A3',
      'bin_barcode': 'BIN-B7',
      'zone_barcode': 'ZONE-1',
      'aisle_barcode': 'AISLE-2',
    };

    test('product barcode, SKU, shelf and bin codes match', () {
      expect(scanMatchesPickItem(item, '8901234567890'), isTrue);
      expect(scanMatchesPickItem(item, 'SKU-100'), isTrue);
      expect(scanMatchesPickItem(item, 'SHELF-A3'), isTrue);
      expect(scanMatchesPickItem(item, 'BIN-B7'), isTrue);
    });

    test('match ignores case and surrounding whitespace', () {
      expect(scanMatchesPickItem(item, '  sku-100 '), isTrue);
      expect(scanMatchesPickItem(item, 'bin-b7'), isTrue);
    });

    test('another item/bin code does not match', () {
      expect(scanMatchesPickItem(item, 'SKU-999'), isFalse);
      expect(scanMatchesPickItem(item, 'BIN-Z9'), isFalse);
      expect(scanMatchesPickItem(item, ''), isFalse);
      expect(scanMatchesPickItem(item, '   '), isFalse);
    });

    test('zone/aisle codes alone do not prove the right bin', () {
      expect(scanMatchesPickItem(item, 'ZONE-1'), isFalse);
      expect(scanMatchesPickItem(item, 'AISLE-2'), isFalse);
    });

    test('item without codes never matches a scan', () {
      expect(scanMatchesPickItem({'id': 1}, 'SKU-100'), isFalse);
    });
  });

  group('short-pick reason is mandatory', () {
    test('full pick needs no reason', () {
      expect(validatePick(quantityToPick: 5, quantityPicked: 5), isNull);
    });

    test('short pick without a reason is rejected', () {
      expect(
        validatePick(quantityToPick: 5, quantityPicked: 3),
        'short_reason_required',
      );
      expect(
        validatePick(quantityToPick: 5, quantityPicked: 0, shortReason: ''),
        'short_reason_required',
      );
    });

    test('each server reason is accepted for a short pick', () {
      for (final reason in pickShortReasons) {
        expect(
          validatePick(
            quantityToPick: 5,
            quantityPicked: 2,
            shortReason: reason,
          ),
          isNull,
          reason: reason,
        );
      }
    });

    test('unknown reason is rejected', () {
      expect(
        validatePick(
          quantityToPick: 5,
          quantityPicked: 2,
          shortReason: 'picker_tired',
        ),
        'short_reason_invalid',
      );
    });

    test('quantity outside 0..needed is rejected', () {
      expect(
        validatePick(quantityToPick: 5, quantityPicked: 6),
        'invalid_quantity',
      );
      expect(
        validatePick(quantityToPick: 5, quantityPicked: -1),
        'invalid_quantity',
      );
      expect(
        validatePick(quantityToPick: 0, quantityPicked: 0),
        'invalid_quantity',
      );
    });
  });

  group('task progress', () {
    Map<String, dynamic> taskWith(List<Map<String, dynamic>> items) => {
      'id': 1,
      'status': 'In Progress',
      'items': items,
    };

    test('counts resolved items from the item list', () {
      final task = taskWith([
        {'id': 1, 'status': 'Picked'},
        {'id': 2, 'status': 'Short Picked'},
        {'id': 3, 'status': 'Pending'},
        {'id': 4, 'status': 'Pending'},
      ]);
      final progress = pickTaskProgress(task);
      expect(progress.total, 4);
      expect(progress.resolved, 2);
      expect(progress.remaining, 2);
      expect(canCompletePickTask(task), isFalse);
    });

    test('queued offline picks count as resolved locally', () {
      final task = taskWith([
        {'id': 1, 'status': 'Picked'},
        {'id': 2, 'status': 'Pending'},
        {'id': 3, 'status': 'Pending'},
      ]);
      final progress = pickTaskProgress(task, queuedItemIds: {2, 3});
      expect(progress.resolved, 3);
      expect(progress.remaining, 0);
      expect(canCompletePickTask(task, queuedItemIds: {2, 3}), isTrue);
    });

    test('falls back to server progress without an item list', () {
      final task = {
        'id': 1,
        'progress': {'total_items': 7, 'resolved_items': 3},
      };
      final progress = pickTaskProgress(task);
      expect(progress.total, 7);
      expect(progress.resolved, 3);
      expect(progress.remaining, 4);
    });

    test('empty task is never completable', () {
      expect(canCompletePickTask({'id': 1, 'items': []}), isFalse);
      expect(canCompletePickTask({'id': 1}), isFalse);
    });
  });

  group('offline queue payload + ownership', () {
    Map<String, dynamic> payload({
      String owner = 'Picker@Example.com',
      int quantityPicked = 2,
      String? shortReason = 'damaged',
    }) => buildQueuedPickPayload(
      ownerEmail: owner,
      taskId: 10,
      itemId: 20,
      quantityToPick: 5,
      quantityPicked: quantityPicked,
      shortReason: shortReason,
      scannedCode: 'SKU-100',
      productName: 'Widget',
      clientEventId: 'pick-test-1',
    );

    test('payload carries type, owner, ids and client_event_id', () {
      final p = payload();
      expect(p['type'], 'pick_item');
      expect(p['owner_email'], 'picker@example.com');
      expect(p['task_id'], 10);
      expect(p['item_id'], 20);
      expect(p['quantity_picked'], 2);
      expect(p['short_reason'], 'damaged');
      expect(p['client_event_id'], 'pick-test-1');
      expect(isQueuedPick(p), isTrue);
    });

    test('full pick drops any short reason', () {
      final p = payload(quantityPicked: 5);
      expect(p['short_reason'], isNull);
    });

    test('only the capturing picker owns the queued pick', () {
      final p = payload();
      expect(queuedEntryBelongsTo(p, 'picker@example.com'), isTrue);
      expect(queuedEntryBelongsTo(p, ' PICKER@example.com '), isTrue);
      expect(queuedEntryBelongsTo(p, 'other@example.com'), isFalse);
      expect(queuedEntryBelongsTo(p, ''), isFalse);
    });

    test('ownerless pick belongs to nobody; legacy POD keeps working', () {
      expect(
        queuedEntryBelongsTo({'type': 'pick_item'}, 'picker@example.com'),
        isFalse,
      );
      expect(
        queuedEntryBelongsTo({'trackingNumber': 'X'}, 'rider@example.com'),
        isTrue,
      );
      expect(
        queuedEntryBelongsTo({
          'owner_email': 'rider@example.com',
        }, 'other@example.com'),
        isFalse,
      );
    });

    test('client event ids are unique', () {
      final ids = List.generate(100, (_) => newClientEventId()).toSet();
      expect(ids.length, 100);
    });
  });

  group('queued overlay', () {
    test('queued short pick shows resolved + sync pending', () {
      final item = {
        'id': 20,
        'status': 'Pending',
        'quantity_to_pick': 5,
        'quantity_picked': 0,
      };
      final queued = buildQueuedPickPayload(
        ownerEmail: 'picker@example.com',
        taskId: 10,
        itemId: 20,
        quantityToPick: 5,
        quantityPicked: 3,
        shortReason: 'insufficient_stock',
        clientEventId: 'pick-test-2',
      );
      final shown = applyQueuedPickToItem(item, queued);
      expect(shown['status'], 'Short Picked');
      expect(shown['quantity_picked'], 3);
      expect(shown['short_reason'], 'insufficient_stock');
      expect(shown['sync_pending'], isTrue);
      // Original server item is untouched.
      expect(item['status'], 'Pending');
    });

    test('queued full pick shows Picked', () {
      final shown = applyQueuedPickToItem(
        {'id': 1, 'status': 'Pending', 'quantity_to_pick': 2},
        {'quantity_to_pick': 2, 'quantity_picked': 2},
      );
      expect(shown['status'], 'Picked');
      expect(shown['sync_pending'], isTrue);
    });
  });
}
