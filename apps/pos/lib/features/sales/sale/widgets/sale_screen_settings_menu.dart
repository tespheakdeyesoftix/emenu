import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../sale_controller.dart';
import '../../../settings/widgets/exchange_rate_card.dart';
import '../../../table_plan/table_plan_controller.dart';
import '../../../table_plan/widgets/table_plan_editor.dart';

class TablePlanViewToggle extends GetView<SaleController> {
  const TablePlanViewToggle({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final grid = controller.tablePlanGrid.value;
    if (controller.orderDeskTab.value != OrderDeskTab.tables ||
        !Get.isRegistered<TablePlanController>()) {
      return const SizedBox.shrink();
    }
    final plan = Get.find<TablePlanController>();
    if (!plan.supported.value || !plan.groups.any((g) => g.layout != null)) {
      return const SizedBox.shrink();
    }
    return IconButton(
      key: const ValueKey('table-plan-toggle-list'),
      tooltip: (grid ? 'table_plan' : 'table_plan_all_tables').tr,
      icon: Icon(grid ? Icons.map_outlined : Icons.grid_view),
      onPressed: () => controller.tablePlanGrid.value = !grid,
    );
  });
}

class SaleScreenSettingsMenu extends GetView<SaleController> {
  const SaleScreenSettingsMenu({super.key, this.tablePlanLargeScreen = false});
  final bool tablePlanLargeScreen;

  @override
  Widget build(BuildContext context) => Obx(
    () => PopupMenuButton<String>(
      key: const ValueKey('sale-screen-settings-menu'),
      enabled: !controller.service.busy.value,
      icon: const Icon(Icons.more_vert),
      onSelected: (value) {
        if (value == 'table-plan') {
          if (!controller.service.register.canAccessSettings) return;
          TablePlanEditor.open(
            context,
            Get.find<TablePlanController>(),
            controller.service,
          );
        } else if (value == 'reload') {
          controller.reloadMenu();
        } else if (value == 'settings') {
          controller.openScreenSettings();
        } else if (value == 'exchange-rate') {
          ExchangeRateDialog.open(context, controller.service.register);
        }
      },
      itemBuilder: (_) => [
        if (controller.service.register.canAccessSettings &&
            tablePlanLargeScreen &&
            controller.showTablePlan &&
            (controller.service.context['capabilities']
                    as Map?)?['table_layout_config'] ==
                true)
          PopupMenuItem(
            value: 'table-plan',
            key: const ValueKey('table-plan-management-menu'),
            child: Text('table_plan_management'.tr),
          ),
        PopupMenuItem(value: 'reload', child: Text('reload_menu'.tr)),
        if (controller.service.register.hasActiveOperator)
          PopupMenuItem(
            value: 'settings',
            child: Text('sell_screen_settings'.tr),
          ),
        if (controller.service.register.hasActiveOperator &&
            ExchangeRateDialog.baseCurrency(controller.service.register) !=
                null)
          PopupMenuItem(
            value: 'exchange-rate',
            child: Text('change_exchange_rate'.tr),
          ),
      ],
    ),
  );
}
