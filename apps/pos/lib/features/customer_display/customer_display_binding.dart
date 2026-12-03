import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'customer_display_controller.dart';
import 'customer_display_service.dart';

class CustomerDisplayBinding extends Bindings {
  CustomerDisplayBinding(this.register);
  final RegisterController register;
  @override
  void dependencies() {
    if (Get.isRegistered<CustomerDisplayController>()) return;
    final service = Get.put(CustomerDisplayService(register), permanent: true);
    Get.put(CustomerDisplayController(service), permanent: true);
  }
}
