import 'package:cheetah_driver_app/utils/device_access.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'picker distinguishes cancel, success, unavailable and changed rider',
    () async {
      var active = true;
      var warnings = 0;
      Future<int?> pick(Future<int?> Function() source) => selectDevicePhoto(
        select: source,
        active: () => active,
        onFailure: () => warnings++,
      );
      expect(await pick(() async => null), isNull);
      expect(await pick(() async => 7), 7);
      expect(warnings, 0);
      expect(await pick(() async => throw Exception()), isNull);
      expect(warnings, 1);
      expect(
        await pick(() async {
          active = false;
          return 8;
        }),
        isNull,
      );
      expect(warnings, 1);
    },
  );

  test('denied or expired session never registers for push', () async {
    var active = true;
    expect(
      await registrationAllowed(
        active: () => active,
        permission: () async => false,
      ),
      isFalse,
    );
    expect(
      await registrationAllowed(
        active: () => active,
        permission: () async {
          active = false;
          return true;
        },
      ),
      isFalse,
    );
  });

  test(
    'Apple registration has bounded retries and optional fallback',
    () async {
      var calls = 0;
      Future<bool> probe(Future<String?> Function()? apple) =>
          registrationAllowed(
            active: () => true,
            permission: () async => true,
            appleToken: apple,
            wait: () async {},
          );
      expect(await probe(null), isTrue);
      expect(await probe(() async => ++calls == 2 ? 'ready' : null), isTrue);
      expect(calls, 2);
      calls = 0;
      expect(
        await probe(() async {
          calls++;
          return null;
        }),
        isFalse,
      );
      expect(calls, 3);
      expect(await probe(() async => throw Exception()), isFalse);
    },
  );
}
