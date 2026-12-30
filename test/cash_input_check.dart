import 'dart:io';

import 'package:cheetah_driver_app/utils/money_format.dart';

// Standalone so the same cases run on a Dart VM without device plugins.
void main() {
  final view = File("lib/views/home_view.dart").readAsStringSync();
  final controller = File('lib/controllers/parcel_controller.dart').readAsStringSync();
  final sync = File('lib/services/offline_sync_service.dart').readAsStringSync();
  final api = File('lib/services/api_service.dart').readAsStringSync();
  if (sync.contains('_memoryQueue.clear()') ||
      !sync.contains('recoverMemoryQueue(') ||
      sync.indexOf('if (_isDuplicate(stored)) return;') > sync.indexOf('await source.copy(dest.path)')) {
    throw StateError('Queue recovery must persist proof before dropping the memory copy');
  }
  if (!sync.contains("permanent: res['cash_review_required'] == true")) {
    throw StateError('Conflicting cash evidence must be retained for dispatch review');
  }
  if (!view.contains('expectedAtCapture: p.codDue') ||
      !controller.contains("'expected_cash_at_capture': expectedAtCapture") ||
      controller.split('expectedAtCapture: expectedAtCapture').length != 3 ||
      !sync.contains("_readDouble(payload['expected_cash_at_capture'])") ||
      !api.contains("request.fields['expected_cash_at_capture']")) {
    throw StateError('Cash due at handover must survive online and queued submission');
  }
  final translations = File(
    "lib/utils/app_translations.dart",
  ).readAsStringSync();
  const hint = "Enter the cash received, or 0 if none (e.g. 12.50).";
  if (!view.contains(hint) ||
      translations.split("'$hint':").length != 24 ||
      translations.contains("Expected cash is pre-filled")) {
    throw StateError("Check the cash entry prompt in all 23 languages");
  }
  for (final value in [
    '1.500,50',
    '1,500.50',
    '1e3',
    '12.349',
    '-1',
    '',
    'NaN',
    '100000000',
  ]) {
    if (parseCollectedUsd(value) != null) {
      throw StateError('Ambiguous cash accepted');
    }
  }
  if (parseCollectedUsd(' 12.60 ') != 12.60 || parseCollectedUsd('0') != 0) {
    throw StateError('Valid cash rejected');
  }
}
