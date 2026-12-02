import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart' show Json;
import '../../../../shared/detail_dialog.dart';

import '../../sale_controller.dart';
import '../../table/table_plan_view.dart';
import '../sale_service.dart';

class SelectTableNumberWidget extends GetView<SaleController> {
  const SelectTableNumberWidget({super.key, this.selectDestination = false});

  final bool selectDestination;

  static Future<Json?> open(
    BuildContext context, {
    bool selectDestination = false,
  }) => showResponsiveDialog<Json>(
    context: context,
    builder: (_) =>
        SelectTableNumberWidget(selectDestination: selectDestination),
  );

  @override
  Widget build(BuildContext context) => DetailDialog(
    title: (selectDestination ? 'sale_change_merge_table' : 'table_plan').tr,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760, maxHeight: 620),
      child: Column(
        children: [
          if (!usesFullScreenDetail(context))
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      (selectDestination
                              ? 'sale_change_merge_table'
                              : 'table_plan')
                          .tr,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'close'.tr,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Obx(() {
              final service = controller.service;
              final tables = service.tables;
              final tableId = service.tableId.value;
              final table = tables
                  .where((row) => row['id'] == tableId)
                  .firstOrNull;
              return GroupedTableCards(
                tables: tables,
                totals: service.tableSaleTotals(tables),
                pendingBills: service.pendingTableBills(tables),
                currency: service.currency,
                configuredColors: service.config['table_status_colors'],
                initialGroupId:
                    table?['group_id'] as String? ?? service.tableGroupId.value,
                tableStatus: service.tableStatus,
                selectedTableId: tableId,
                onTableTap: selectDestination
                    ? (_, table) => Navigator.pop(context, table)
                    : null,
              );
            }),
          ),
        ],
      ),
    ),
  );
}
