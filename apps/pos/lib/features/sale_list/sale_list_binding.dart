import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'sale_list_controller.dart';
import 'sale_list_services.dart';

class SaleListBinding extends Bindings {
  SaleListBinding(this.register);
  final RegisterController register;

  @override
  void dependencies() {
    if (!Get.isRegistered<SaleListService>()) {
      Get.lazyPut<SaleListService>(
        () => SaleListService(register.sales, historyBrowser: true),
      );
    }
    if (!Get.isRegistered<SaleListController>()) {
      Get.lazyPut<SaleListController>(
        () => SaleListController(Get.find<SaleListService>()),
      );
    }
  }
}
