import 'package:emenu_pos/core/device_mode.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/user_permissions.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sale_list/sale_list_services.dart';
import 'package:emenu_pos/features/settings/widgets/device_mode_card.dart';
import 'package:emenu_pos/features/online_orders/online_order_service.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/receipt_register_fixture.dart';
import 'online_order_widget_test.dart' show PreviewService;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tz.initializeTimeZones);
  late ReceiptTestRegister register;
  var closed = false;
  setUp(() async {
    closed = false;
    FlutterSecureStorage.setMockInitialValues({});
    register = await ReceiptTestRegister.create(
      (_, _, _, {onPrinted}) async {},
    );
  });
  tearDown(() async {
    Get.reset();
    if (!closed) {
      await register.sales.flushCart();
      await register.database.close();
    }
  });

  test(
    'mode persists across controller restart and POS restores permissions',
    () async {
      await register.loadDeviceMode();
      expect(register.mobileOrderMode, false);
      await register.setDeviceMode(DeviceMode.mobileOrder);
      final restarted = RegisterController(register.database);
      await restarted.loadDeviceMode();
      expect(restarted.mobileOrderMode, true);
      expect(register.sales.canProcessPayment, false);
      await register.setDeviceMode(DeviceMode.pos);
      expect(register.sales.canProcessPayment, true);
      await restarted.loadDeviceMode();
      expect(restarted.mobileOrderMode, false);
    },
  );

  test(
    'mobile order blocks owner permissions and direct financial commands',
    () async {
      await register.setDeviceMode(DeviceMode.mobileOrder);
      register.addSampleSale();
      for (final permission in mobileOrderBlockedPermissions) {
        expect(
          allowsUserAction(register.context, 'owner', permission),
          false,
          reason: permission,
        );
      }
      expect(register.sales.canStartPayment, false);
      expect(register.sales.canVoidBills, false);
      expect(register.sales.canSubmit, true);
      expect(await register.sales.checkout([]), isNull);
      expect(register.errors, isNotEmpty);
      expect(register.cart, isNotEmpty);
      for (final action in RegisterAction.values.where(
        (action) =>
            action != RegisterAction.hold &&
            action != RegisterAction.requestTableBills,
      )) {
        await expectLater(
          register.sendCommand(action, {}),
          throwsFormatException,
          reason: action.name,
        );
      }
      await expectLater(register.sales.openCashDrawer(), throwsFormatException);
      await expectLater(
        register.readShiftManagement({'kind': 'history'}),
        throwsFormatException,
      );
      await expectLater(
        register.readShiftCashMovements('shift'),
        throwsFormatException,
      );
      await expectLater(register.shiftPreview('shift'), throwsFormatException);
      expect(await register.operation('/working-days', {}), false);
      register.tab.value = RegisterController.settingsTab;
      register.selectTab(RegisterController.historyTab);
      expect(register.tab.value, RegisterController.settingsTab);
      register.selectTab(RegisterController.shiftTab);
      expect(register.tab.value, RegisterController.settingsTab);
    },
  );

  test(
    'mobile order submits a real order and refuses to void the saved bill',
    () async {
      await register.setDeviceMode(DeviceMode.mobileOrder);
      register.addSampleSale();
      expect(await register.sales.submitOrder(), true);
      final bill = await register.requestedBill();
      expect(bill.payload, contains('occupied'));
      expect(await register.sales.discardBill(bill, reason: 'test'), false);
      expect(
        await register.database.watchHeldBills(profileId: 'front').first,
        hasLength(1),
      );
    },
  );

  test('mode cannot change during pending operations', () async {
    register.commandPending.value = true;
    await expectLater(
      register.setDeviceMode(DeviceMode.mobileOrder),
      throwsFormatException,
    );
    expect(register.deviceMode.value, DeviceMode.pos);
  });

  test('clearing the session safely clears order history in mobile mode', () async {
    await register.setDeviceMode(DeviceMode.mobileOrder);
    final history = SaleListService(register.sales);
    history.start();
    register.snapshot.value = null;
    expect(history.rows, isEmpty);
    history.stop();
  });

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('device mode modal saves and cancels on $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(body: DeviceModeCard(register: register)),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('device-mode-card')));
      await tester.pumpAndSettle();
      final mobile = find.byKey(const ValueKey('device-mode-mobile_order'));
      await tester.ensureVisible(mobile);
      await tester.tap(mobile);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(register.mobileOrderMode, false);
      await tester.tap(find.byKey(const ValueKey('device-mode-card')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(mobile);
      await tester.tap(mobile);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(register.mobileOrderMode, true);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Mobile order mode'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        await register.sales.flushCart();
        await register.database.close();
        closed = true;
      });
    });
  }

  for (final online in [false, true]) {
    testWidgets(
      'phone order mode hides reports and keeps online feature=$online',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final config =
            register.snapshot.value!['context']['profile']['config'] as Map;
        config['table_mode'] = 'disabled';
        config['accept_online_order'] = online;
        register.deviceMode.value = DeviceMode.mobileOrder;
        Get.put<OnlineOrderService>(PreviewService(register));
        await tester.pumpWidget(
          GetMaterialApp(
            locale: const Locale('en'),
            translations: PosTranslations(),
            home: RegisterShell(register),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Pay'), findsNothing);
        expect(find.text('Quick pay'), findsNothing);
        expect(find.byType(NavigationBar), findsNothing);
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ListTile, 'Sales'), findsNothing);
        expect(find.widgetWithText(ListTile, 'Shift'), findsNothing);
        expect(
          find.widgetWithText(ListTile, 'Online orders'),
          online ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(() async {
          await register.sales.flushCart();
          await register.database.close();
          closed = true;
        });
      },
    );
  }
}
