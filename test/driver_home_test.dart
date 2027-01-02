import 'package:flutter/material.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:cheetah_driver_app/controllers/auth_controller.dart';
import 'package:cheetah_driver_app/controllers/parcel_controller.dart';
import 'package:cheetah_driver_app/controllers/wallet_controller.dart';
import 'package:cheetah_driver_app/views/home_view.dart';
import 'package:cheetah_driver_app/utils/constants.dart';
import 'package:cheetah_driver_app/models/parcel_model.dart';

class PreviewAuth extends AuthController {
  @override
  // Test doubles must skip the production network and location startup.
  // ignore: must_call_super
  void onInit() {}
}

class PreviewParcels extends ParcelController {
  @override
  // Test doubles must skip the production network and location startup.
  // ignore: must_call_super
  void onInit() {}
}

class PreviewWallet extends WalletController {
  @override
  // Test doubles must skip the production network and location startup.
  // ignore: must_call_super
  void onInit() {}
}

void main() {
  testWidgets(
    'Driver home renders the first route stop and location preference',
    (t) async {
      Get.testMode = true;
      addTearDown(() {
        Get.reset();
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });
      final auth = Get.put<AuthController>(PreviewAuth());
      auth.userName.value = 'Demo Driver';
      auth.branchName.value = 'Central Branch';
      auth.branchCity.value = 'Karachi';
      final pc = Get.put<ParcelController>(PreviewParcels());
      Get.put<WalletController>(PreviewWallet());
      pc.filteredParcels.assignAll([
        for (final n in [1, 2, 3])
          ParcelModel.fromJson({
            'id': n,
            'tracking_number': 'SAMPLE-00$n',
            'status': 'Out for Delivery',
            'service_type': 'Standard',
            'receiver_name': 'Sample recipient $n',
            'receiver_address': 'Unit $n, Example Street',
            'payment_status': n == 1 ? 'COD' : 'Paid',
            'amount': '25.00',
            'cod_amount': '25.00',
            'route_sequence': n,
            'route_leg_km': n * 1.5,
            'sender_name': 'Example Store',
          }),
      ]);
      pc.parcelsList.assignAll(pc.filteredParcels);
      pc.totalAssigned.value = 3;
      pc.stats.value = ParcelStats(
        outForDelivery: 3,
        inTransit: 0,
        deliveredToday: 0,
        codTotal: 0,
      );
      t.view.physicalSize = const Size(430, 932);
      t.view.devicePixelRatio = 1;
      final view = HomeView();
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: GetMaterialApp(
            debugShowCheckedModeBanner: false,
            home: view,
            theme: ThemeData.dark().copyWith(
              scaffoldBackgroundColor: AppColors.background,
              primaryColor: AppColors.primary,
              colorScheme: const ColorScheme.dark(
                primary: AppColors.primary,
                secondary: AppColors.accentGreen,
              ),
            ),
          ),
        ),
      );

      await t.pump();
      await t.pump(const Duration(seconds: 2));
      expect(t.takeException(), isNull);
      expect(find.byType(SwitchListTile, skipOffstage: false), findsOneWidget);
      expect(find.textContaining('SAMPLE-001'), findsWidgets);
      expect(find.textContaining('Route stop 1'), findsOneWidget);
    },
  );
}
