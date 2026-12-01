import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'online_order_controller.dart';
import 'online_order_service.dart';

class OnlineOrderBinding extends Bindings {
  OnlineOrderBinding(this.register);
  final RegisterController register;
  @override
  void dependencies() {
    if (!Get.isRegistered<OnlineOrderService>()) {
      Get.put(OnlineOrderService(register));
    }
    if (!Get.isRegistered<OnlineOrderController>()) {
      Get.put(OnlineOrderController(Get.find<OnlineOrderService>()));
    }
  }
}
