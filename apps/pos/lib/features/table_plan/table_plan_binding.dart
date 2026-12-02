import 'dart:async';

import 'package:get/get.dart';

import '../sales/sales_register.dart';
import 'table_plan_controller.dart';
import 'table_plan_service.dart';

class TablePlanBinding extends Bindings {
  TablePlanBinding(this.register);
  final SalesRegister register;
  @override
  void dependencies() {
    if (Get.isRegistered<TablePlanController>()) return;
    final service = Get.put(
      TablePlanService.forRegister(register),
      permanent: true,
    );
    Get.put<TablePlanController>(
      _RegisterTablePlanController(service, register),
      permanent: true,
    );
  }

  static void dispose() {
    Get.delete<TablePlanController>(force: true);
    Get.delete<TablePlanService>(force: true);
  }
}

class _RegisterTablePlanController extends TablePlanController {
  _RegisterTablePlanController(super.service, this.register);
  final SalesRegister register;
  Worker? _watch;
  Timer? _refresh;
  Object? _scope;
  @override
  void onInit() {
    super.onInit();
    _watch = everAll([
      register.installation,
      register.operator,
      register.snapshot,
      register.online,
    ], (_) => _sync());
    _sync();
    _refresh = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(refreshDisplay()),
    );
  }

  void _sync() {
    final setup = register.installation.value;
    final context = register.snapshot.value == null
        ? const <String, dynamic>{}
        : register.context;
    final available =
        (context['capabilities'] as Map?)?['table_layout_config'] == true;
    final scope = (
      setup?.apiOrigin,
      setup?.businessId,
      setup?.profileId,
      register.operator.value?.id,
      available,
    );
    final changed = scope != _scope;
    final reconnected = !online.value && register.online.value;
    if (changed) {
      _scope = scope;
      clearScope();
    }
    supported.value = available;
    online.value = register.online.value;
    readOnly.value =
        context['read_only'] == true ||
        register.operator.value?.accessRevoked == true;
    if (changed || reconnected) unawaited(refreshDisplay());
  }

  @override
  void onClose() {
    _watch?.dispose();
    _refresh?.cancel();
    super.onClose();
  }
}
