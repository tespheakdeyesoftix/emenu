import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:emenu_pos/features/customer_display/customer_display_entrypoint.dart'
    as customer_display;

import 'package:timezone/data/latest_all.dart' as timezones;

import 'core/business_registers.dart';
import 'core/app_language.dart';
import 'core/register_access.dart';
import 'core/register_directory.dart';
import 'features/register/register_controller.dart';
import 'features/settings/theme_settings.dart';
import 'ui/register_app.dart';
import 'ui/pos_splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final screen = ValueNotifier<Widget>(const PosSplashApp());
  runApp(
    ValueListenableBuilder<Widget>(
      valueListenable: screen,
      builder: (_, page, _) => page,
    ),
  );
  // Display the window before opening storage or initializing the register.
  await WidgetsBinding.instance.endOfFrame;
  try {
    await _initializePos(screen);
  } catch (error, stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'POS startup',
      ),
    );
    screen.value = const PosSplashApp(
      error: Text(
        'Unable to start ePOS. Please close the app and try again.',
        textAlign: TextAlign.center,
      ),
    );
  }
}

@pragma('vm:entry-point')
void customerDisplayMain() {
  customer_display.customerDisplayMain();
}

Future<void> _initializePos(ValueNotifier<Widget> screen) async {
  timezones.initializeTimeZones();
  final support = await registerSupportDirectory();
  const dataProfile = String.fromEnvironment('POS_DATA_PROFILE');
  if (dataProfile.isNotEmpty &&
      !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$').hasMatch(dataProfile)) {
    throw ArgumentError.value(
      dataProfile,
      'POS_DATA_PROFILE',
      'Use up to 64 letters, digits, hyphens, or underscores.',
    );
  }
  final folder = dataProfile.isEmpty
      ? support
      : Directory('${support.path}${Platform.pathSeparator}$dataProfile');
  await folder.create(recursive: true);
  final registers = BusinessRegisters(folder);
  await registers.restore();
  final themeSettings = ThemeSettings();
  await themeSettings.restore();

  RegisterController mount(RegisterAccess access, Locale locale) {
    late final RegisterController controller;
    controller = RegisterController(
      access.database,
      access: access,
      businessRegisters: registers,
      openBusiness: (key, slug, origin) async {
        final next = await registers.open(key);
        try {
          // Open and migrate before leaving the working sign-in screen.
          await next.database.installation();
          await registers.select(key, slug, origin);
        } catch (_) {
          await next.database.close();
          rethrow;
        }
        final currentLocale = Get.locale ?? locale;
        screen.value = const PosSplashApp();
        await WidgetsBinding.instance.endOfFrame;
        late final RegisterController target;
        try {
          await controller.stop();
          await Get.deleteAll(force: true);
          await access.database.close();
        } finally {
          Get.reset();
          target = mount(next, currentLocale);
        }
        // Let the new app install its login bindings before accepting sign-in.
        await WidgetsBinding.instance.endOfFrame;
        await target.initialLoad;
        return target;
      },
    );
    Get.put(controller);
    screen.value = PosApp(initialLocale: locale, themeSettings: themeSettings);
    return controller;
  }

  final locale = await const AppLanguage().restore();
  mount(await registers.open(), locale);
}
