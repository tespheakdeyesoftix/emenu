import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/seating_labels.dart';
import '../../../../core/pos_api.dart' show ProfileReload;
import '../../../../shared/detail_dialog.dart' show usesFullScreenDetail;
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
      tooltip: context.seatingText(grid ? 'table_plan' : 'table_plan_all_tables'),
      icon: Icon(grid ? Icons.map_outlined : Icons.grid_view),
      onPressed: () => controller.tablePlanGrid.value = !grid,
    );
  });
}

class SaleScreenSettingsMenu extends GetView<SaleController> {
  const SaleScreenSettingsMenu({super.key, this.tablePlanLargeScreen = false});
  final bool tablePlanLargeScreen;

  Future<void> _chooseReload(BuildContext context) async {
    final compact = usesFullScreenDetail(context);
    final scope = compact
        ? await showModalBottomSheet<ProfileReload>(
            context: context,
            useRootNavigator: true,
            useSafeArea: true,
            isScrollControlled: true,
            showDragHandle: true,
            builder: (_) => const _ReloadMenuChoices(bottomSheet: true),
          )
        : await showDialog<ProfileReload>(
            context: context,
            builder: (_) => const _ReloadMenuChoices(),
          );
    if (scope != null && context.mounted && !controller.isClosed) {
      await controller.reloadProfileSection(scope);
    }
  }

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
          _chooseReload(context);
        } else if (value == 'settings') {
          controller.openScreenSettings();
        } else if (value == 'exchange-rate') {
          ExchangeRateDialog.open(context, controller.service.register);
        } else if (value == 'table-status-legend') {
          controller.service.setShowTableStatusLegend(
            !controller.showTableStatusLegend.value,
          );
        } else if (value == 'create-order-fab') {
          controller.service.setShowCreateOrderFab(
            !controller.showCreateOrderFab.value,
          );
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
            child: Text(context.seatingText('table_plan_management')),
          ),
        PopupMenuItem(value: 'reload', child: Text('reload_menu'.tr)),
        if (controller.service.register.hasActiveOperator)
          PopupMenuItem(
            value: 'settings',
            child: Text('sell_screen_settings'.tr),
          ),
        if (ExchangeRateDialog.canChange(controller.service.register) &&
            ExchangeRateDialog.baseCurrency(controller.service.register) !=
                null)
          PopupMenuItem(
            value: 'exchange-rate',
            child: Text('change_exchange_rate'.tr),
          ),
        if (controller.showTablePlan) ...[
          const PopupMenuDivider(),
          PopupMenuItem<String>(
            key: const ValueKey('sale-menu-show-table-status-legend'),
            value: 'table-status-legend',
            child: Row(
              children: [
                Expanded(child: Text(context.seatingText('table_status_legend_show'))),
                IgnorePointer(
                  child: ExcludeSemantics(
                    child: Switch(
                      value: controller.showTableStatusLegend.value,
                      onChanged: (_) {},
                    ),
                  ),
                ),
              ],
            ),
          ),
          PopupMenuItem<String>(
            key: const ValueKey('sale-menu-show-create-order-fab'),
            value: 'create-order-fab',
            child: Row(
              children: [
                Expanded(child: Text('create_order_fab_show'.tr)),
                IgnorePointer(
                  child: ExcludeSemantics(
                    child: Switch(
                      value: controller.showCreateOrderFab.value,
                      onChanged: (_) {},
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

class _ReloadMenuChoices extends StatelessWidget {
  const _ReloadMenuChoices({this.bottomSheet = false});
  final bool bottomSheet;

  @override
  Widget build(BuildContext context) {
    final title = 'reload_menu'.tr;
    final choices = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        for (final (scope, icon) in [
          (ProfileReload.settings, Icons.settings_outlined),
          (ProfileReload.catalog, Icons.inventory_2_outlined),
        ])
          Card.outlined(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(icon),
              title: Text('reload_${scope.name}'.tr),
              subtitle: Text('reload_${scope.name}_hint'.tr),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(context, scope),
            ),
          ),
      ],
    );
    if (!bottomSheet) {
      return AlertDialog(
        title: Text(title),
        content: SizedBox(width: 380, child: choices),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
        ],
      );
    }
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            choices,
          ],
        ),
      ),
    );
  }
}
