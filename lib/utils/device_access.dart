/// Cancellation is normal. Ignore late picker results after logout or a closed sheet.
Future<T?> selectDevicePhoto<T>({
  required Future<T?> Function() select,
  required bool Function() active,
  required void Function() onFailure,
}) async {
  if (!active()) return null;
  try {
    final result = await select();
    return active() ? result : null;
  } catch (_) {
    if (active()) onFailure();
    return null;
  }
}

/// Push is optional. A permission prompt or Apple registration may finish after logout.
Future<bool> registrationAllowed({
  required bool Function() active,
  required Future<bool> Function() permission,
  Future<String?> Function()? appleToken,
  Future<void> Function()? wait,
}) async {
  try {
    if (!active() || !await permission() || !active()) return false;
    if (appleToken == null) return true;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (!active()) return false;
      final value = await appleToken();
      if (!active()) return false;
      if (value != null && value.isNotEmpty) return true;
      if (attempt < 2) {
        if (wait != null) {
          await wait();
        } else {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
    }
  } catch (_) {
    return false;
  }
  return false;
}
