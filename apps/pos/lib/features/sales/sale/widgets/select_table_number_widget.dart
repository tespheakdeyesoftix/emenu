import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/seating_labels.dart';
import '../../../../core/pos_api.dart' show Json;
import '../../../../shared/detail_dialog.dart';

import '../../sale_controller.dart';
import '../../table/table_plan_view.dart';
import '../sale_service.dart';

enum TablePickerMode {
  browse('table_plan'),
  changeOrMerge('sale_change_merge_table'),
  assign('table_plan_select_table');

  const TablePickerMode(this.titleKey);
  final String titleKey;
}

class SelectTableNumberWidget extends GetView<SaleController> {
  const SelectTableNumberWidget({
    super.key,
    this.mode = TablePickerMode.browse,
  });

  final TablePickerMode mode;

  static Future<Json?> open(
    BuildContext context, {
    TablePickerMode mode = TablePickerMode.browse,
  }) => showResponsiveDialog<Json>(
    context: context,
    builder: (_) => SelectTableNumberWidget(mode: mode),
  );

  @override
  Widget build(BuildContext context) => DetailDialog(
    title: context.seatingText(mode.titleKey),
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
                      context.seatingText(mode.titleKey),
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
              final tables = mode == TablePickerMode.assign
                  ? service.tables.where(service.canSeatSaleAtTable).toList()
                  : service.tables;
              if (mode == TablePickerMode.assign && tables.isEmpty) {
                return Center(child: Text(context.seatingText('no_available_sale_tables')));
              }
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
                onTableTap: mode == TablePickerMode.browse
                    ? null
                    : (_, table) => Navigator.pop(context, table),
              );
            }),
          ),
        ],
      ),
    ),
  );
}
