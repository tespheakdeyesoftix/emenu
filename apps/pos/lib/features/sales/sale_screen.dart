import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/forms/search_input_field.dart';
import '../../core/pos_api.dart';

import 'sale/sell_view.dart';
import 'sale/widgets/sale_screen_settings_menu.dart';
import 'sale_controller.dart';
import 'table/table_plan_view.dart';
import 'table/order_desk_history.dart';

typedef SaleLayout = Widget Function(
  Widget body, {
  Widget? search,
  Widget? trailing,
});

/// The sales entry point hosts either the table plan or the current sale.
class SaleScreen extends GetView<SaleController> {
  const SaleScreen({super.key, required this.layout})
    : orderPanel = null,
      onProductSelected = null,
      orderQuantities = const {};

  const SaleScreen.order({
    super.key,
    required this.layout,
    required Widget this.orderPanel,
    required ValueChanged<Json> this.onProductSelected,
    required this.orderQuantities,
  });

  final SaleLayout layout;
  final Widget? orderPanel;
  final ValueChanged<Json>? onProductSelected;
  final Map<String, num> orderQuantities;

  @override
  Widget build(BuildContext context) {
    Widget sale() => layout(
      SellView(
        orderPanel: orderPanel,
        onProductSelected: onProductSelected,
        orderQuantities: orderQuantities,
      ),
      trailing: orderPanel == null ? const SaleScreenSettingsMenu() : null,
      search: SearchInputField(
        controller: controller.search,
        onChanged: controller.searchChanged,
        onClear: controller.clearSearch,
        onSubmitted: (input) {
          final product = controller.searchSubmitted(input);
          if (product == null) return;
          if (onProductSelected != null) {
            onProductSelected!(product);
          } else {
            controller.addProduct(context, product);
          }
        },
      ),
    );
    // A reopened bill already identifies its table, including tableless orders.
    if (orderPanel != null) return sale();
    return Obx(
      () => controller.showTablePlan
          ? OrderDeskHistory(
              key: ValueKey(controller.service.installation.value?.profileId),
              sales: controller.service,
              child: layout(
                const TablePlanView(),
                trailing: const SaleScreenSettingsMenu(),
              ),
            )
          : sale(),
    );
  }
}
