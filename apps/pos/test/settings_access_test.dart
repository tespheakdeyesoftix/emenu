import 'package:emenu_pos/core/device_mode.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/online_orders/online_order_service.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_screen_settings.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_screen_settings_menu.dart';
import 'package:emenu_pos/features/settings/setting_binding.dart';
import 'package:emenu_pos/features/settings/setting_screen.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'online_order_widget_test.dart' show PreviewService;
import 'support/receipt_register_fixture.dart';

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
    register.snapshot.value!['context']['profile']['config']['table_mode'] =
        'disabled';
  });
  tearDown(() async {
    Get.reset();
    if (!closed) await register.database.close();
  });

  RegisterOperator actor(String role, {bool revoked = false}) =>
      RegisterOperator(
        id: role,
        email: '$role@example.test',
        displayName: role,
        role: role,
        failedPins: 0,
        accessRevoked: revoked,
      );

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    Get.reset();
    await tester.runAsync(() async {
      await register.sales.flushCart();
      await register.database.close();
      closed = true;
    });
  }

  test('only an active owner may navigate to or change settings', () async {
    SaleBinding(register).dependencies();
    for (final user in [
      actor('manager'),
      actor('cashier'),
      actor('staff'),
      actor('owner', revoked: true),
      null,
    ]) {
      register.operator.value = user;
      expect(register.canAccessSettings, false);
      register.tab.value = RegisterController.sellTab;
      register.selectTab(RegisterController.settingsTab);
      expect(register.tab.value, RegisterController.sellTab);
      expect(register.message.value, 'PERMISSION_DENIED');
      await expectLater(
        register.setDeviceMode(DeviceMode.mobileOrder),
        throwsFormatException,
      );
      expect(register.deviceMode.value, DeviceMode.pos);
      expect(
        await register.sales.saveScreenSettings(const SaleScreenSettings()),
        false,
      );
      await Get.find<SaleController>().openScreenSettings();
      expect(register.message.value, 'PERMISSION_DENIED');
    }
    register.operator.value = actor('owner');
    expect(register.canAccessSettings, true);
    register.selectTab(RegisterController.settingsTab);
    expect(register.tab.value, RegisterController.settingsTab);
    await register.setDeviceMode(DeviceMode.mobileOrder);
    expect(register.deviceMode.value, DeviceMode.mobileOrder);
  });

  testWidgets('direct settings screen hides content when owner changes', (
    tester,
  ) async {
    SaleBinding(register).dependencies();
    SettingBinding(register).dependencies();
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: const Scaffold(body: SettingScreen()),
      ),
    );
    expect(find.byKey(const ValueKey('device-mode-card')), findsOneWidget);
    for (final role in ['manager', 'cashier', 'staff']) {
      register.operator.value = actor(role);
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNothing);
      expect(find.byKey(const ValueKey('device-mode-card')), findsNothing);
    }
    register.operator.value = actor('owner');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('device-mode-card')), findsOneWidget);
    await cleanup(tester);
  });

  testWidgets('sell menu exposes settings only to owner but keeps reload', (
    tester,
  ) async {
    SaleBinding(register).dependencies();
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: const Scaffold(body: SaleScreenSettingsMenu()),
      ),
    );
    for (final role in ['owner', 'manager', 'cashier', 'staff']) {
      register.operator.value = actor(role);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sale-screen-settings-menu')));
      await tester.pumpAndSettle();
      final settings = find.byWidgetPredicate(
        (widget) =>
            widget is PopupMenuItem<String> && widget.value == 'settings',
      );
      expect(settings, role == 'owner' ? findsOneWidget : findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PopupMenuItem<String> && widget.value == 'reload',
        ),
        findsOneWidget,
      );
      Navigator.of(tester.element(find.byType(PopupMenuItem<String>).first))
          .pop();
      await tester.pumpAndSettle();
    }
    await cleanup(tester);
  });

  for (final width in [390.0, 1280.0]) {
    testWidgets('settings navigation is owner-only at width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Get.put<OnlineOrderService>(PreviewService(register));
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      if (width < 800) {
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
      }
          expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
      for (final role in ['manager', 'cashier', 'staff']) {
        register.operator.value = actor(role);
        await tester.pumpAndSettle();
            expect(find.byIcon(Icons.settings_outlined), findsNothing);
      }
      if (width < 800) {
        Navigator.of(tester.element(find.byType(Drawer))).pop();
        await tester.pumpAndSettle();
      }
      // Also defend a stale or directly assigned tab, not just menu clicks.
      register.tab.value = RegisterController.settingsTab;
      await tester.pumpAndSettle();
      expect(find.byType(SettingScreen), findsNothing);
      register.operator.value = actor('owner');
      await tester.pumpAndSettle();
      expect(find.byType(SettingScreen), findsOneWidget);
      register.operator.value = actor('cashier');
      await tester.pumpAndSettle();
      expect(find.byType(SettingScreen), findsNothing);
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });
  }
}
