import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'setting_controller.dart';
import 'setting_services.dart';

class SettingBinding extends Bindings {
  SettingBinding(this.register);
  final RegisterController register;
  @override
  void dependencies() {
    if (!Get.isRegistered<SettingService>()) {
      Get.lazyPut(() => SettingService(register));
    }
    if (!Get.isRegistered<SettingController>()) {
      Get.lazyPut(() => SettingController(Get.find<SettingService>()));
    }
  }
}
