import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'core/business_registers.dart';
import 'core/register_access.dart';
import 'features/register/register_controller.dart';
import 'ui/register_app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  timezones.initializeTimeZones();
  final support = await getApplicationSupportDirectory();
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
  final screen = ValueNotifier<Widget>(const SizedBox.shrink());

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
        screen.value = const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(body: Center(child: CircularProgressIndicator())),
        );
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
    screen.value = PosApp(initialLocale: locale);
    return controller;
  }

  mount(await registers.open(), const Locale('km'));
  runApp(
    ValueListenableBuilder<Widget>(
      valueListenable: screen,
      builder: (_, page, _) => page,
    ),
  );
}
