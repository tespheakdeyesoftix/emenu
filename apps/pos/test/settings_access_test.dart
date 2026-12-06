import 'package:emenu_pos/core/device_mode.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/online_orders/online_order_service.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_screen_settings.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_screen_settings_menu.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_screen_setting_dialog_widget.dart';
import 'package:emenu_pos/features/settings/widgets/exchange_rate_card.dart';
import 'package:emenu_pos/features/settings/setting_binding.dart';
import 'package:emenu_pos/features/settings/setting_screen.dart';
import 'package:emenu_pos/features/settings/theme_settings.dart';
import 'package:emenu_pos/features/settings/widgets/theme_setting_dialog_widget.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/shared/color_picker_dialog_widget.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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

  test('active staff can save selling preferences while register settings require an owner', () async {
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
      final active = user?.accessRevoked == false;
      final settings = SaleScreenSettings(orderProductListWidth: 400 + (user?.role.length ?? 0));
      final before = await register.database.readUiPreferences();
      expect(await register.sales.saveScreenSettings(settings), active);
      final saved = await register.database.readUiPreferences();
      if (active) {
        expect(saved?['order_product_list_width'], settings.orderProductListWidth);
      } else {
        expect(saved, before);
        await Get.find<SaleController>().openScreenSettings();
        expect(register.message.value, 'PERMISSION_DENIED');
      }
    }
    register.operator.value = actor('owner');
    expect(register.canAccessSettings, true);
    register.selectTab(RegisterController.settingsTab);
    expect(register.tab.value, RegisterController.settingsTab);
    await register.setDeviceMode(DeviceMode.mobileOrder);
    expect(register.deviceMode.value, DeviceMode.mobileOrder);
  });

  for (final (width, language, scale, twoColumns) in [
    (390.0, 'en', 1.0, false),
    (1200.0, 'en', 1.0, true),
    (340.0, 'km', 1.6, false),
  ]) {
    testWidgets('Settings groups and typography at ${width}px in $language', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(tester.view.reset);
      SettingBinding(register).dependencies();
      await tester.pumpWidget(
        GetMaterialApp(
          locale: Locale(language),
          supportedLocales: const [Locale('en'), Locale('km')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          translations: PosTranslations(),
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text('settings'.tr)),
              body: const SettingScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final device = tester.getTopLeft(find.text('settings_this_register'.tr));
      final printing = tester.getTopLeft(
        find.text('settings_printing_reports'.tr),
      );
      if (twoColumns) {
        expect(printing.dy, device.dy);
        expect(printing.dx, greaterThan(device.dx));
      } else {
        expect(printing.dx, device.dx);
        expect(printing.dy, greaterThan(device.dy));
      }
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) {
        expect(tile.titleTextStyle?.fontSize, 16);
        expect(tile.subtitleTextStyle?.fontSize, 14);
      }
      expect(find.text('local_reset_title'.tr), findsOneWidget);
      register.paired.value = true;
      await tester.pumpAndSettle();
      expect(find.text('local_reset_title'.tr), findsNothing);
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });
  }

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.windows,
    TargetPlatform.iOS,
  ]) {
    testWidgets('Settings checks platform and owner access on ${platform.name}', (
      tester,
    ) async {
      SaleBinding(register).dependencies();
      SettingBinding(register).dependencies();
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          theme: ThemeData(platform: platform),
          home: const Scaffold(body: SettingScreen()),
        ),
      );
      final updates = find.byKey(const ValueKey('check-for-update'));
      final updateMatches = platform == TargetPlatform.android
          ? findsOneWidget
          : findsNothing;
      expect(find.byKey(const ValueKey('device-mode-card')), findsOneWidget);
      expect(updates, updateMatches);
      for (final role in ['manager', 'cashier', 'staff']) {
        register.operator.value = actor(role);
        await tester.pumpAndSettle();
        expect(find.byType(ListTile), findsNothing);
        expect(find.byKey(const ValueKey('device-mode-card')), findsNothing);
      }
      register.operator.value = actor('owner');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('device-mode-card')), findsOneWidget);
      expect(updates, updateMatches);
      await cleanup(tester);
    });
  }

  for (final width in [390.0, 1280.0]) {
    testWidgets('Settings applies or cancels POS color changes at width $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 844);
      addTearDown(tester.view.reset);
      final settings = ThemeSettings();
      SettingBinding(register, themeSettings: settings).dependencies();
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          theme: AppTheme.light,
          home: const Scaffold(body: SettingScreen()),
        ),
      );
      await tester.pumpAndSettle();
      final screen = find.byType(SettingScreen);
      final dialog = find.byType(ThemeSettingDialogWidget);
      Color primary() => Theme.of(tester.element(screen)).colorScheme.primary;
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('App theme'));
      expect(dialog, findsOneWidget);
      final cards = find.descendant(of: dialog, matching: find.byType(Card));
      expect(cards, findsNWidgets(11));
      expect(tester.getSize(cards.first).height, greaterThanOrEqualTo(70));
      await tap(find.text('Slate'));
      expect(
        find.descendant(of: cards.at(9), matching: find.byIcon(Icons.check_circle)),
        findsOneWidget,
      );
      await tap(find.text('Cancel'));
      expect(primary(), AppTheme.light.colorScheme.primary);
      expect(settings.selection.preset, PosThemePreset.original);

      await tap(find.text('App theme'));
      await tap(find.text('Ocean'));
      await tap(find.text('Save'));
      expect(settings.selection.preset, PosThemePreset.ocean);
      expect(
        primary(),
        const ThemeSelection(preset: PosThemePreset.ocean)
            .buildTheme()
            .colorScheme
            .primary,
      );

      await tap(find.text('App theme'));
      await tap(find.text('Custom'));
      await tap(find.text('Primary color'));
      expect(find.byType(ColorPickerDialogWidget), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(3));
      const customPrimary = Color(0xff13579b);
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), '#13579B');
      await tester.pumpAndSettle();
      await tap(find.text('Apply'));
      await tap(find.text('Accent color'));
      await tap(find.byTooltip('#AD1457'));
      await tap(find.text('Apply'));
      await tap(find.text('Save'));
      expect(dialog, findsNothing);
      expect(settings.selection.preset, isNull);
      expect(settings.selection.palette.primary, customPrimary);
      expect(settings.selection.palette.accent, PosThemePreset.plum.accent);
      expect(
        primary(),
        settings.selection.buildTheme().colorScheme.primary,
      );
      expect(primary(), isNot(AppTheme.light.colorScheme.primary));

      await tap(find.text('App theme'));
      await tap(find.text('Default'));
      await tap(find.text('Save'));
      expect(primary(), AppTheme.light.colorScheme.primary);
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    });
  }

  testWidgets('selling settings are available while the rate editor requires permission', (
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
    for (final (role, grant, allowed) in <(String, bool?, bool)>[
      ('owner', false, true),
      ('manager', null, false),
      ('manager', false, false),
      ('manager', true, true),
      ('cashier', true, true),
      ('staff', false, false),
    ]) {
      register.snapshot.value!['context']['operator'] = {
        'id': role,
        'role': role,
        'permissions': {'allow_change_currency_exchange_rate': ?grant},
      };
      register.operator.value = actor(role);
      register.snapshot.refresh();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sale-screen-settings-menu')));
      await tester.pumpAndSettle();
      final settings = find.byWidgetPredicate(
        (widget) =>
            widget is PopupMenuItem<String> && widget.value == 'settings',
      );
      expect(settings, findsOneWidget);
      expect(
        find.text('Change exchange rate'),
        allowed ? findsOneWidget : findsNothing,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is PopupMenuItem<String> && widget.value == 'reload',
        ),
        findsOneWidget,
      );
      await tester.tap(settings);
      await tester.pumpAndSettle();
      expect(find.byType(SaleScreenSettingDialogWidget), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      if (!allowed) continue;
      await tester.tap(find.byKey(const ValueKey('sale-screen-settings-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change exchange rate'));
      await tester.pumpAndSettle();
      expect(find.byType(ExchangeRateDialog), findsOneWidget);
      expect(find.text('1 USD = 4,000 KHR'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
    await cleanup(tester);
  });

  testWidgets('phone settings truncate the rounding hint and push full-screen POS pages', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SaleBinding(register).dependencies();
    SettingBinding(register).dependencies();
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: const Scaffold(body: SettingScreen()),
      ),
    );

    final hint = find.text('settings_rounding_summary'.tr);
    expect(tester.widget<Text>(hint).maxLines, 2);
    expect(tester.widget<Text>(hint).overflow, TextOverflow.ellipsis);
    await tester.ensureVisible(find.text('Currency rounding'));
    await tester.tap(find.text('Currency rounding'));
    await tester.pumpAndSettle();
    final fullHint = find.descendant(of: find.byType(AlertDialog), matching: find.text('currency_rounding_hint'.tr));
    expect(tester.widget<Text>(fullHint).maxLines, isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    for (final label in ['Offline POS server', 'Client device']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      final title = find.descendant(of: find.byType(AppBar), matching: find.text(label));
      final route = ModalRoute.of(tester.element(title));
      expect(route, isA<MaterialPageRoute<void>>());
      expect((route! as MaterialPageRoute<void>).fullscreenDialog, isTrue);
      expect(tester.getSize(find.byType(Scaffold)), const Size(390, 844));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(SettingScreen), findsOneWidget);
    }
    await cleanup(tester);
  });

  testWidgets('Settings opens distinct server and client dialogs', (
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

    final dialog = find.byType(AlertDialog);
    Finder inDialog(String label) =>
        find.descendant(of: dialog, matching: find.text(label));
    Future<void> open(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(inDialog(label), findsOneWidget);
    }

    await open('Offline POS server');
    expect(inDialog('Set up offline server'), findsOneWidget);
    expect(inDialog('Find nearby servers'), findsNothing);
    expect(inDialog('Pair this till'), findsNothing);
    register.hosting.value = true;
    await tester.pumpAndSettle();
    expect(inDialog('New pairing code'), findsOneWidget);
    expect(inDialog('Reset offline server'), findsOneWidget);
    await tester.tap(inDialog('Reset offline server'));
    await tester.pumpAndSettle();
    await tester.tap(inDialog('Cancel'));
    await tester.pumpAndSettle();
    expect(register.hosting.value, true);
    register.hosting.value = false;
    await tester.pumpAndSettle();
    await tester.tap(inDialog('Close'));
    await tester.pumpAndSettle();

    await open('Client device');
    expect(inDialog('Find nearby servers'), findsOneWidget);
    expect(inDialog('Pair this till'), findsOneWidget);
    expect(inDialog('Set up offline server'), findsNothing);
    expect(inDialog('Reset offline server'), findsNothing);

    register.hosting.value = true;
    await tester.pumpAndSettle();
    expect(inDialog('Pair this till'), findsNothing);
    expect(inDialog('Find nearby servers'), findsNothing);
    expect(
      inDialog(
        'This device is the main register. Open Offline POS server to manage paired devices.',
      ),
      findsOneWidget,
    );

    register.hosting.value = false;
    register.paired.value = true;
    register.online.value = false;
    await tester.pumpAndSettle();
    expect(inDialog('Store disconnected'), findsOneWidget);
    register.online.value = true;
    await tester.pumpAndSettle();
    expect(inDialog('Store connected'), findsOneWidget);
    expect(inDialog('Pair this till'), findsNothing);

    await tester.tap(inDialog('Close'));
    await tester.pumpAndSettle();
    await open('Offline POS server');
    expect(inDialog('Paired to the store register'), findsOneWidget);
    expect(inDialog('Set up offline server'), findsNothing);
    expect(tester.takeException(), isNull);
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
