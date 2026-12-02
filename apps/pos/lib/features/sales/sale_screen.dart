import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/forms/search_input_field.dart';

import 'sale/sell_view.dart';
import 'sale/widgets/sale_screen_settings_menu.dart';
import 'sale_controller.dart';
import 'table/table_plan_view.dart';
import 'table/order_desk_history.dart';
import '../table_plan/table_plan_models.dart';

typedef SaleLayout = Widget Function(
  Widget body, {
  Widget? search,
  Widget? trailing,
});

/// The sales entry point hosts either the table plan or the current sale.
class SaleScreen extends GetView<SaleController> {
  const SaleScreen({super.key, required this.layout});

  final SaleLayout layout;

  @override
  Widget build(BuildContext context) {
    Widget sale() => layout(
      const SellView(),
      trailing: const SaleScreenSettingsMenu(),
      search: SearchInputField(
        autofocus: MediaQuery.sizeOf(context).width < 800,
        controller: controller.search,
        onChanged: controller.searchChanged,
        onClear: controller.clearSearch,
        onSubmitted: (input) {
          final product = controller.searchSubmitted(input);
          if (product == null) return;
          controller.addProduct(context, product);
        },
      ),
    );
    return LayoutBuilder(
      builder: (context, box) => Obx(() {
        final tablePlan = controller.showTablePlan;
        final screen = tablePlan
            ? layout(
                const TablePlanView(),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (box.maxWidth >= tablePlanBreakpoint)
                      const TablePlanViewToggle(),
                    SaleScreenSettingsMenu(
                      tablePlanLargeScreen: box.maxWidth >= tablePlanBreakpoint,
                    ),
                  ],
                ),
              )
            : sale();
        if (!tablePlan && controller.service.tableMode == 'required') {
          return screen;
        }
        return OrderDeskHistory(
          key: ValueKey(controller.service.installation.value?.profileId),
          sales: controller.service,
          child: screen,
        );
      }),
    );
  }
}
