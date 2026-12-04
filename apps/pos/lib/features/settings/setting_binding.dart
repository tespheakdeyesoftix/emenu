import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'setting_controller.dart';
import 'setting_services.dart';
import 'theme_settings.dart';

class SettingBinding extends Bindings {
  SettingBinding(this.register, {this.themeSettings});
  final RegisterController register;
  final ThemeSettings? themeSettings;
  @override
  void dependencies() {
    if (!Get.isRegistered<SettingService>()) {
      Get.lazyPut(() => SettingService(register));
    }
    if (!Get.isRegistered<SettingController>()) {
      Get.lazyPut(() => SettingController(Get.find<SettingService>()));
    }
    if (!Get.isRegistered<ThemeSettings>()) {
      Get.lazyPut(() => themeSettings ?? ThemeSettings());
    }
  }
}
