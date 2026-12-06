import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'sale_list_controller.dart';
import 'sale_list_services.dart';

class SaleListBinding extends Bindings {
  SaleListBinding(this.register);
  final RegisterController register;

  @override
  void dependencies() {
    // The register shell can mount while the profile-switch dialog is open.
    // Keep history dependencies alive until the shell releases them.
    if (!Get.isRegistered<SaleListService>()) {
      Get.put(
        SaleListService(register.sales, historyBrowser: true),
        permanent: true,
      );
    }
    if (!Get.isRegistered<SaleListController>()) {
      Get.put(
        SaleListController(Get.find<SaleListService>()),
        permanent: true,
      );
    }
  }
}
