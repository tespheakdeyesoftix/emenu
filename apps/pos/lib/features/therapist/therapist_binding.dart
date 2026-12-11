import 'package:get/get.dart';

import '../register/register_controller.dart';
import 'therapist_controller.dart';
import 'therapist_service.dart';

class TherapistBinding extends Bindings {
  TherapistBinding(this.register);

  final RegisterController register;

  @override
  void dependencies() {
    if (Get.isRegistered<TherapistController>()) return;
    final service = Get.put(TherapistService(register), permanent: true);
    Get.put(TherapistController(service), permanent: true);
  }

  static void dispose() {
    Get.delete<TherapistController>(force: true);
    Get.delete<TherapistService>(force: true);
  }
}
