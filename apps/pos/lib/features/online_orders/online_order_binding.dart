import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'online_order_controller.dart';
import 'online_order_service.dart';

class OnlineOrderBinding extends Bindings {
  OnlineOrderBinding(this.register);
  final RegisterController register;
  @override
  void dependencies() {
    // RegisterShell owns these dependencies and disposes them on sign-out.
    // It can mount while the sign-in loading route is still active.
    if (!Get.isRegistered<OnlineOrderService>()) {
      Get.put(OnlineOrderService(register), permanent: true);
    }
    if (!Get.isRegistered<OnlineOrderController>()) {
      Get.put(
        OnlineOrderController(Get.find<OnlineOrderService>()),
        permanent: true,
      );
    }
  }
}
