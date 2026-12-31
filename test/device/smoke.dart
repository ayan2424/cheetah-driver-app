// CI-only entry point. Start the real app without any account or API credentials.
import 'dart:convert';
import 'dart:io';
import 'package:cheetah_driver_app/main.dart' as app;
import 'package:cheetah_driver_app/views/home/qr_scanner_view.dart';
import 'package:cheetah_driver_app/views/login_view.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

T? mountedWidget<T extends Widget>() {
  T? found;
  void visit(Element e) {
    final widget = e.widget;
    if (widget is T) found = widget;
    if (found == null) e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

Future<void> waitUntil(bool Function() ready) async {
  for (var i = 0; i < 150; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (ready()) return;
  }
  throw StateError('Device did not reach the expected view');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final report = File('${Directory.systemTemp.path}/device-smoke.txt');
  Future<void> mark(String step) =>
      report.writeAsString('$step\n', mode: FileMode.append, flush: true);
  try {
    app.main();
    await waitUntil(
      () =>
          mountedWidget<LoginView>() != null &&
          mountedWidget<EditableText>() != null,
    );
    await mark('LOGIN_READY');
    if (Platform.isAndroid) {
      await Future<void>.delayed(const Duration(seconds: 2));
      final result = Get.to<String>(() => const QrScannerView());
      await waitUntil(
        () =>
            mountedWidget<MobileScanner>()?.controller?.value.isRunning == true,
      );
      final scanner = mountedWidget<MobileScanner>()!;
      final controller = scanner.controller!;
      if (!controller.value.hasCameraPermission) {
        throw StateError('No camera permission');
      }
      await mark('CAMERA_READY');
      const samples = [
        String.fromEnvironment('QR_FRAME'),
        String.fromEnvironment('LINEAR_FRAME'),
      ];
      BarcodeCapture? last;
      for (var i = 0; i < samples.length; i++) {
        final file = File('${Directory.systemTemp.path}/sample$i.png');
        await file.writeAsBytes(base64Decode(samples[i]));
        last = await controller.analyzeImage(file.path);
        if (last == null || last.barcodes.first.rawValue != 'QA3410000726') {
          throw StateError('Fixture $i did not decode');
        }
        await mark(i == 0 ? 'QR_READ' : 'CODE39_READ');
      }
      // Exercise the actual screen callback without using a live parcel.
      scanner.onDetect!(last!);
      if (await result != 'QA3410000726') {
        throw StateError('Wrong scanner result');
      }
      await mark('SCAN_RETURNED');
    }
    await mark('DEVICE_PASS');
  } catch (error) {
    await mark('DEVICE_FAILURE ${error.runtimeType}');
    rethrow;
  }
}
