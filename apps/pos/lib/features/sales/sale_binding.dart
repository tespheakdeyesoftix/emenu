import 'package:get/get.dart';

import '../register/register_controller.dart';
import '../shifts/widgets/open_shift_dialog_widget.dart';
import 'sale/sale_service.dart';
import 'sale_controller.dart';

class SaleBinding extends Bindings {
  SaleBinding(this.register);

  final RegisterController register;

  @override
  void dependencies() {
    if (!Get.isRegistered<SaleService>()) {
      Get.put<SaleService>(register.sales);
    }
    if (!Get.isRegistered<SaleController>()) {
      // RegisterShell owns this controller across dialogs and tab changes.
      Get.put<SaleController>(
        SaleController(
          Get.find<SaleService>(),
          onOpenOperatingSetup: (context) =>
              openRegisterOperatingSetup(context, register, confirmShift: true),
        ),
        permanent: true,
      );
    }
  }
}
