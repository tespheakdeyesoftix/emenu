import 'package:drift/native.dart';
import 'package:emenu_pos/auths/login_screen.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart'
    show SaleDraftMethods;
import 'package:emenu_pos/features/sales/sale/widgets/cart_footer.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_item_row.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_summary.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_cart_screen.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/settings/theme_settings.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'support/receipt_register_fixture.dart';

class _ThemeRegister extends RegisterController {
  _ThemeRegister(super.database);

  // Skip register background services on the activation screen.
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  void onReady() {}
}

double contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance();
  final b = background.computeLuminance();
  return ((a > b ? a : b) + .05) / ((a < b ? a : b) + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(timezones.initializeTimeZones);

  testWidgets('POS restores and updates its theme on a dark device', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    addTearDown(Get.reset);
    Get.put<RegisterController>(
      _ThemeRegister(db)..stage.value = RegisterStage.activation,
    );
    FlutterSecureStorage.setMockInitialValues({
      ThemeSettings.storageKey: '{"preset":"teal"}',
    });
    final settings = ThemeSettings();
    await settings.restore();
    await tester.pumpWidget(
      PosApp(initialLocale: const Locale('en'), themeSettings: settings),
    );
    await tester.pumpAndSettle();
    final login = find.byType(LoginScreen);
    Color primary() => Theme.of(tester.element(login)).colorScheme.primary;
    expect(primary(), settings.selection.buildTheme().colorScheme.primary);
    expect(primary(), isNot(AppTheme.light.colorScheme.primary));

    Get.changeTheme(AppTheme.light);
    await tester.pumpAndSettle();
    expect(primary(), AppTheme.light.colorScheme.primary);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the open cart updates its backgrounds with the POS theme', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final register = (await tester.runAsync(
      () => ReceiptTestRegister.create((_, _, _) async {}),
    ))!;
    addTearDown(() async {
      Get.reset();
      await tester.runAsync(register.database.close);
    });
    SaleBinding(register).dependencies();
    await tester.runAsync(() async {
      register.add(
        const CartLine({'id': 'coffee', 'name': 'Coffee', 'price_minor': 700}),
      );
      await register.sales.flushCart();
    });
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        themeMode: ThemeMode.light,
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: const SaleCartScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final footer = find.byType(CartFooter);
    final footerSurface = find
        .descendant(of: footer, matching: find.byType(Material))
        .first;
    final postingDate = find.byKey(const ValueKey('bill-posting-date'));
    final chipSurface = find.descendant(
      of: postingDate,
      matching: find.byType(Material),
    );
    final groupIcon = find.byIcon(Icons.receipt_long_outlined);
    final groupHeader = find
        .ancestor(of: groupIcon, matching: find.byType(Material))
        .first;
    final item = find.byType(CartItemRow);
    final summarySurface = find
        .descendant(
          of: find.byType(CartSummary),
          matching: find.byType(DecoratedBox),
        )
        .first;
    Material groupSurface() =>
        tester.element(groupIcon).findAncestorWidgetOfExactType<Material>()!;
    final footerRect = tester.getRect(footer);
    expect(tester.widget<Material>(footerSurface).color, Colors.black);
    expect(
      tester.widget<Material>(chipSurface).color,
      AppTheme.light.colorScheme.secondaryContainer,
    );
    expect(groupSurface().color, AppTheme.light.colorScheme.inverseSurface);
    expect(tester.getSize(groupHeader).height, lessThanOrEqualTo(26));
    expect(tester.getSize(item).height, lessThanOrEqualTo(65));

    final custom = AppTheme.colored(
      primary: const Color(0xff1565c0),
      accent: const Color(0xffad1457),
      background: const Color(0xff00838f),
    );
    Get.changeTheme(custom);
    await tester.pumpAndSettle();
    final colors = custom.colorScheme;
    expect(tester.widget<Material>(footerSurface).color, colors.primary);
    expect(tester.widget<Material>(chipSurface).color, colors.primaryContainer);
    expect(groupSurface().color, colors.secondary);
    expect(tester.widget<Icon>(groupIcon).color, colors.onSecondary);
    expect(
      (tester.widget<DecoratedBox>(summarySurface).decoration as BoxDecoration)
          .color,
      colors.surface,
    );
    expect(tester.getRect(footer), footerRect);
    await tester.tap(groupHeader);
    await tester.pumpAndSettle();
    expect(item, findsNothing);
    await tester.tap(groupHeader);
    await tester.pumpAndSettle();
    expect(item, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  test('all 10 presets preserve control sizes and readable colors', () {
    expect(PosThemePreset.values.length, 10);
    expect(const ThemeSelection().buildTheme(), same(AppTheme.light));
    final themes = [
      for (final preset in PosThemePreset.values)
        ThemeSelection(preset: preset).buildTheme(),
      AppTheme.colored(
        primary: Colors.white,
        accent: Colors.yellow,
        background: Colors.black,
      ),
    ];
    expect(
      themes.take(10).map((theme) => theme.colorScheme.primary).toSet(),
      hasLength(10),
    );
    for (final theme in themes) {
      final colors = theme.colorScheme;
      expect(
        theme.navigationBarTheme.height,
        AppTheme.light.navigationBarTheme.height,
      );
      expect(
        theme.inputDecorationTheme.contentPadding,
        AppTheme.light.inputDecorationTheme.contentPadding,
      );
      expect(
        theme.textTheme.bodyMedium?.fontSize,
        AppTheme.light.textTheme.bodyMedium?.fontSize,
      );
      for (final (foreground, background) in [
        (colors.onPrimary, colors.primary),
        (colors.onSecondary, colors.secondary),
        (colors.primary, colors.primaryContainer),
        (colors.onSurface, theme.scaffoldBackgroundColor),
        (colors.onSurfaceVariant, colors.surfaceContainerHighest),
      ]) {
        expect(contrast(foreground, background), greaterThanOrEqualTo(4.5));
      }
    }
  });

  test(
    'theme settings persist custom colors and fall back for invalid data',
    () async {
      FlutterSecureStorage.setMockInitialValues({
        ThemeSettings.storageKey: '{"preset":"custom","custom":[0,1,2]}',
      });
      final settings = ThemeSettings();
      await settings.restore();
      expect(settings.selection.preset, PosThemePreset.original);
      const custom = (
        primary: Color(0xff13579b),
        accent: Color(0xffabcdef),
        background: Color(0xff2468ac),
      );
      await settings.save(
        const ThemeSelection(preset: PosThemePreset.ocean, custom: custom),
      );
      final restored = ThemeSettings();
      await restored.restore();
      expect(restored.selection.preset, PosThemePreset.ocean);
      expect(restored.selection.custom, custom);
      await restored.save(const ThemeSelection(preset: null, custom: custom));
      await settings.restore();
      expect(settings.selection.preset, isNull);
      expect(settings.selection.palette, custom);
    },
  );

  test('workspace text stays readable on both cards and the canvas', () {
    final theme = AppTheme.light;
    for (final style in [
      theme.textTheme.headlineMedium,
      theme.textTheme.headlineSmall,
      theme.textTheme.titleLarge,
      theme.textTheme.titleMedium,
      theme.textTheme.titleSmall,
      theme.textTheme.bodyLarge,
      theme.textTheme.bodyMedium,
      theme.textTheme.bodySmall,
    ]) {
      expect(style?.color, isNotNull);
      expect(
        contrast(style!.color!, theme.colorScheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(style.color!, theme.scaffoldBackgroundColor),
        greaterThanOrEqualTo(4.5),
      );
    }
    expect(
      contrast(AppColors.muted, theme.scaffoldBackgroundColor),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('monochrome controls keep accessible contrast', () {
    final scheme = AppTheme.light.colorScheme;
    expect(scheme.secondary, const Color(0xfff5f5f5));
    expect(scheme.surface, Colors.white);
    for (final (foreground, background) in [
      (scheme.onPrimary, scheme.primary),
      (scheme.onPrimaryContainer, scheme.primaryContainer),
      (scheme.onSecondary, scheme.secondary),
      (scheme.onSecondaryContainer, scheme.secondaryContainer),
      (scheme.onSecondaryContainer, scheme.surface),
      (scheme.onTertiary, scheme.tertiary),
      (scheme.onTertiaryContainer, scheme.tertiaryContainer),
      (scheme.onInverseSurface, scheme.inverseSurface),
      (scheme.primary, scheme.secondaryContainer),
      (scheme.onErrorContainer, scheme.errorContainer),
      (scheme.primary, AppColors.card),
      (scheme.primary, AppColors.selectedCard),
      (AppColors.cardMuted, AppColors.card),
      (AppColors.cardMuted, AppColors.selectedCard),
      (scheme.onSurface, AppColors.menuCard),
    ]) {
      expect(contrast(foreground, background), greaterThanOrEqualTo(4.5));
    }
    for (final color in [
      AppColors.canvas,
      AppColors.card,
      AppColors.selectedCard,
      scheme.primary,
      scheme.primaryContainer,
      scheme.secondary,
      scheme.secondaryContainer,
      scheme.tertiary,
      scheme.tertiaryContainer,
      scheme.inverseSurface,
      scheme.inversePrimary,
      scheme.onSurface,
      scheme.onSurfaceVariant,
      scheme.outline,
    ]) {
      expect(color.r, color.g);
      expect(color.g, color.b);
    }
    expect(contrast(scheme.outline, scheme.surface), greaterThanOrEqualTo(3));
  });
}
