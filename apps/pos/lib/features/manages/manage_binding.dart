import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'manage_service.dart';
import 'product_mangement/product_controller.dart';

class ManageBinding extends Bindings {
  ManageBinding(RegisterController register)
    : service = ManageService(register);
  final ManageService service;
  @override
  void dependencies() {
    Get.lazyPut(() => ProductController(service));
  }
}
