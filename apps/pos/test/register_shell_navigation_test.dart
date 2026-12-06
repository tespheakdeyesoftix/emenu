import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/customer_display/customer_display_controller.dart';
import 'package:emenu_pos/features/customer_display/customer_display_models.dart';
import 'package:emenu_pos/features/customer_display/customer_display_platform.dart';
import 'package:emenu_pos/features/customer_display/customer_display_service.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/shared/register_app_bar.dart';
import 'package:emenu_pos/shared/register_navigation_rail.dart';
import 'package:emenu_pos/shared/window_fullscreen.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'support/receipt_register_fixture.dart';

class _Display extends CustomerDisplayController {
  _Display(RegisterController register)
    : super(CustomerDisplayService(register, platform: _DisplayPlatform()));

  int launches = 0;
  @override
  Future<void> launch(BuildContext context) async => launches++;
}

class _DisplayPlatform extends CustomerDisplayPlatform {
  @override
  Future<List<CustomerScreen>> screens() async => [];
  @override
  Future<void> open(String id) async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> publish(Map<String, dynamic> snapshot) async {}
  @override
  void dispose() {}
}

void main() {
  setUpAll(timezones.initializeTimeZones);

  testWidgets('register mode sits beside the profile or in the compact drawer', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 850);
    addTearDown(tester.view.reset);
    final register = (await tester.runAsync(
      () => ReceiptTestRegister.create((_, _, _) async {}),
    ))!;
    register.stage.value = RegisterStage.ready;
    register.tab.value = RegisterController.tablesTab;
    Get.put<CustomerDisplayController>(_Display(register), permanent: true);
    await tester.pumpWidget(GetMaterialApp(
      locale: const Locale('en'),
      translations: PosTranslations(),
      home: RegisterShell(register),
    ));
    await tester.pumpAndSettle();

    final direct = find.text('Direct Online');
    final server = find.text('Offline Server');
    final client = find.text('Paired Till');
    final appBar = find.byType(RegisterAppBar);
    final profile = find.descendant(of: appBar, matching: find.text('Front'));
    expect(find.descendant(of: appBar, matching: direct), findsOneWidget);
    expect(tester.getRect(direct).left, greaterThan(tester.getRect(profile).right));
    final colors = <Color?>{tester.widget<Text>(direct).style?.color};

    final snapshot = register.snapshot.value!;
    register.snapshot.value = {
      ...snapshot,
      'context': {...jsonObject(snapshot['context']), 'store_operations': true},
    };
    await tester.pumpAndSettle();
    expect(server, findsOneWidget);
    colors.add(tester.widget<Text>(server).style?.color);

    register.paired.value = true;
    register.online.value = true;
    await tester.pumpAndSettle();
    expect(client, findsOneWidget);
    colors.add(tester.widget<Text>(client).style?.color);
    expect(colors, hasLength(3));

    tester.view.physicalSize = const Size(390, 480);
    await tester.pumpAndSettle();
    expect(client, findsNothing);
    await tester.tap(find.byTooltip(
      MaterialLocalizations.of(tester.element(find.byType(RegisterShell)))
          .openAppDrawerTooltip,
    ));
    await tester.pumpAndSettle();
    final drawer = find.byType(Drawer);
    final header = find.ancestor(of: client, matching: find.byType(Card));
    expect(find.descendant(of: header, matching: client), findsOneWidget);

    register.online.value = false;
    await tester.pumpAndSettle();
    expect(find.descendant(of: header, matching: client), findsOneWidget);
    expect(find.descendant(of: header, matching: find.text('Store disconnected')), findsOneWidget);
    final footer = find.descendant(of: drawer, matching: find.byTooltip('lock_out'.tr));
    final menu = find.descendant(of: drawer, matching: find.byType(ListView));
    final menuScroll = find.descendant(of: menu, matching: find.byType(Scrollable));
    final headerPosition = tester.getTopLeft(header);
    final footerPosition = tester.getBottomRight(footer);
    await tester.drag(menu, const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(menuScroll).position.pixels, greaterThan(0));
    expect(tester.getTopLeft(header), headerPosition);
    expect(tester.getBottomRight(footer), footerPosition);
    expect(footer.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    Get.reset();
    await tester.runAsync(register.database.close);
  });

  testWidgets('branch feature switches hide POS destinations and actions', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 900);
    addTearDown(tester.view.reset);
    final register = (await tester.runAsync(
      () => ReceiptTestRegister.create((_, _, _) async {}),
    ))!;
    register.stage.value = RegisterStage.ready;
    register.tab.value = RegisterController.tablesTab;
    Get.put<CustomerDisplayController>(_Display(register), permanent: true);
    final snapshot = register.snapshot.value!;
    final context = jsonObject(snapshot['context']);
    final profile = jsonObject(context['profile']);
    void applyFeatures(Json setting) {
      register.snapshot.value = {
        ...snapshot,
        'context': {
          ...context,
          'profile': {
            ...profile,
            'config': {
              ...jsonObject(profile['config']),
              'accept_online_order': true,
            },
          },
          'pos_feature_setting': setting,
        },
      };
    }

    applyFeatures({});
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: RegisterShell(register),
      ),
    );
    await tester.pumpAndSettle();
    List<String> railLabels() {
      final rail = tester.widget<RegisterNavigationRail>(
        find.byType(RegisterNavigationRail),
      );
      return [...rail.destinations, ...rail.footer]
          .whereType<RegisterRailItem>()
          .map((item) => item.label)
          .toList();
    }

    final featureLabels = [
      'bk_bookings'.tr,
      'online_orders'.tr,
      'cd_title'.tr,
      'manage'.tr,
    ];
    expect(railLabels(), containsAll(featureLabels));
    applyFeatures({
      'booking': false,
      'online_order': false,
      'customer_display': false,
      'manage': false,
    });
    await tester.pumpAndSettle();
    for (final label in featureLabels) {
      expect(railLabels(), isNot(contains(label)));
    }
    expect(railLabels(), contains('sell'.tr));
    for (final tab in [
      RegisterController.bookingsTab,
      RegisterController.onlineOrdersTab,
      RegisterController.manageTab,
    ]) {
      register.selectTab(tab);
      expect(register.tab.value, RegisterController.tablesTab);
    }

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    Get.reset();
    await tester.runAsync(register.database.close);
  });

  testWidgets(
    'rail overflow preserves actions, permissions and drawer access',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 500);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var fullscreen = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        WindowFullscreen.channel,
        (call) async {
          if (call.method == 'toggleFullscreen') fullscreen = !fullscreen;
          return fullscreen;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          WindowFullscreen.channel,
          null,
        ),
      );
      final register = (await tester.runAsync(
        () => ReceiptTestRegister.create((_, _, _) async {}),
      ))!;
      final display = _Display(register);
      Get.put<CustomerDisplayController>(display, permanent: true);
      register.online.value = true;
      register.stage.value = RegisterStage.ready;
      register.tab.value = RegisterController.tablesTab;
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          builder: (_, child) => WindowFullscreen(
            onError: () => fail('Fullscreen failed'),
            child: child!,
          ),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      final more = find.byKey(const ValueKey('register-rail-more'));
      expect(more, findsOneWidget);
      expect(find.byTooltip('user_profile'.tr).hitTestable(), findsOneWidget);

      final rail = find.byType(RegisterNavigationRail);
      final labels = tester
          .widget<RegisterNavigationRail>(rail)
          .destinations
          .whereType<RegisterRailItem>()
          .map((item) => item.label)
          .toList();
      expect(
        register.canManageProducts,
        isTrue,
        reason: '${register.stage.value}, ${register.operator.value?.role}',
      );
      expect(labels.indexOf('manage'.tr), labels.indexOf('customers'.tr) + 1);

      final bar = find.byType(RegisterAppBar);
      final tableActions = find.byKey(
        const ValueKey('sale-screen-settings-menu'),
      );
      for (final width in [940.0, 1100.0]) {
        tester.view.physicalSize = Size(width, 500);
        await tester.pumpAndSettle();
        expect(
          tester.getRect(tableActions).right,
          closeTo(tester.getRect(bar).right, 1),
        );
        expect(
          find.byType(WindowFullscreenButton).hitTestable(),
          findsOneWidget,
        );
      }

      await tester.tap(find.byTooltip('Enter fullscreen (F11)'));
      await tester.pumpAndSettle();
      expect(fullscreen, isTrue);
      register.tab.value = RegisterController.sellTab;
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit fullscreen (F11)'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Enter fullscreen (F11)'), findsOneWidget);

      register.tab.value = RegisterController.historyTab;
      await tester.pumpAndSettle();
      final viewOptions = find.descendant(
        of: bar,
        matching: find.byTooltip('history_view_options'.tr),
      );
      expect(viewOptions, findsOneWidget);
      expect(
        tester.getRect(viewOptions).right,
        closeTo(tester.getRect(bar).right, 8),
      );
      expect(find.byIcon(Icons.fullscreen), findsNothing);
      expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
      register.tab.value = RegisterController.tablesTab;
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('cart_more'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'cd_title'.tr));
      await tester.pumpAndSettle();
      expect(display.launches, 1);
      await tester.tap(find.byTooltip('cart_more'.tr));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(MenuItemButton, 'switch_user'.tr),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(MenuItemButton, 'lock_out'.tr),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(MenuItemButton, 'settings'.tr));
      await tester.pumpAndSettle();
      expect(register.tab.value, RegisterController.settingsTab);
      expect(find.byType(WindowFullscreenButton), findsNothing);
      expect(
        tester
            .widget<RegisterRailItem>(
              find.descendant(
                of: more,
                matching: find.byType(RegisterRailItem),
              ),
            )
            .selected,
        isTrue,
      );

      register.operator.value = register.operator.value!.copyWith(
        role: 'cashier',
      );
      register.tab.value = RegisterController.tablesTab;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('cart_more'.tr));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'settings'.tr), findsNothing);
      await tester.tap(find.byTooltip('cart_more'.tr));
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(390, 760);
      await tester.pumpAndSettle();
      expect(find.byType(WindowFullscreenButton), findsNothing);
      await tester.tap(
        find.byTooltip(
          MaterialLocalizations.of(tester.element(find.byType(RegisterShell)))
              .openAppDrawerTooltip,
        ),
      );
      await tester.pumpAndSettle();
      final drawer = find.byType(Drawer);
      final displayButton = find.descendant(
        of: drawer,
        matching: find.byTooltip('cd_title'.tr),
      );
      final lockButton = find.descendant(
        of: drawer,
        matching: find.byTooltip('lock_out'.tr),
      );
      await tester.ensureVisible(displayButton);
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(displayButton).dy,
        tester.getCenter(lockButton).dy,
      );
      expect(
        tester.getCenter(displayButton).dx,
        lessThan(tester.getCenter(lockButton).dx),
      );
      await tester.tap(displayButton);
      await tester.pumpAndSettle();
      expect(display.launches, 2);
      expect(find.byType(Drawer), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      Get.reset();
      await tester.runAsync(register.database.close);
    },
    variant: TargetPlatformVariant({TargetPlatform.windows}),
  );
}
