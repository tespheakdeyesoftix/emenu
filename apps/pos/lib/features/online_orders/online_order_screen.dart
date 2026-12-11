import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/seating_labels.dart';
import 'online_order_controller.dart';
import 'online_order_model.dart';
import 'widgets/online_order_status.dart';

class OnlineOrderScreen extends GetView<OnlineOrderController> {
  const OnlineOrderScreen({super.key, this.showHeading = true});
  final bool showHeading;
  @override
  Widget build(BuildContext context) => Obx(() {
    final service = controller.service;
    final rows = controller.filtered;
    final theme = Theme.of(context);
    final scrollBehavior = ScrollConfiguration.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScrollConfiguration(
          behavior: scrollBehavior.copyWith(
            dragDevices: {
              ...scrollBehavior.dragDevices,
              PointerDeviceKind.mouse,
            },
          ),
          child: SingleChildScrollView(
            key: const ValueKey('online-status-scroll'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              spacing: 8,
              children: [
                for (final status in [
                  '',
                  'submitted',
                  'accepted',
                  'completed',
                  'cancelled',
                ])
                  ChoiceChip(
                    key: ValueKey('online-status-$status'),
                    showCheckmark: false,
                    selected: controller.statusFilter.value == status,
                    onSelected: (_) => controller.statusFilter.value = status,
                    backgroundColor: onlineStatusColor(
                      context,
                      status,
                    ).withValues(alpha: .07),
                    selectedColor: onlineStatusColor(
                      context,
                      status,
                    ).withValues(alpha: .16),
                    side: BorderSide(
                      color: onlineStatusColor(context, status).withValues(
                        alpha: controller.statusFilter.value == status
                            ? .6
                            : .18,
                      ),
                    ),
                    labelStyle: TextStyle(
                      color: onlineStatusColor(context, status),
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          (status.isEmpty ? 'online_all' : 'online_$status').tr,
                          maxLines: 1,
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: onlineStatusColor(
                              context,
                              status,
                            ).withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            service.orders
                                .where(
                                  (order) =>
                                      status.isEmpty || order.status == status,
                                )
                                .length
                                .toString(),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (service.error.value != null || service.syncError.value != null)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              service.syncError.value != null
                  ? '${'online_retry_pending'.tr}\n${service.syncError.value}'
                  : service.error.value!,
            ),
          ),
        if (service.loading.value || controller.busy.value)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.inbox_outlined,
                        size: 56,
                        color: theme.colorScheme.outline,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        (service.loading.value
                                ? 'online_loading'
                                : 'online_empty')
                            .tr,
                      ),
                    ],
                  ),
                )
              : controller.tableView.value
              ? _table(context, rows)
              : _cards(context, rows),
        ),
      ],
    );
  });
  Widget _cards(BuildContext context, List<OnlineOrder> rows) => LayoutBuilder(
    builder: (context, constraints) => GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: (constraints.maxWidth / 320).floor().clamp(1, 6),
        mainAxisExtent:
            176.0 +
            (MediaQuery.textScalerOf(context).scale(20) - 20)
                    .clamp(0.0, double.infinity)
                    .toDouble() *
                4,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final order = rows[index];
        return Card.outlined(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => controller.showDetail(context, order),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '#${order.number}',
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      OnlineOrderStatus(order.status),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.table_restaurant_outlined, size: 21),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${context.seatingText('online_table')} ${order.table}',
                          style: Theme.of(context).textTheme.titleLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    onlineTime(
                      context,
                      order,
                      controller.service.register.sales.business['timezone']
                          as String?,
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Spacer(),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: Text('${order.quantity} ${'online_items'.tr}'),
                      ),
                      if (controller.service.review(order.id) != null)
                        const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: Icon(Icons.point_of_sale, size: 18),
                        ),
                      Text(
                        onlineMoney(order.total, order.currency),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  Widget _table(
    BuildContext context,
    List<OnlineOrder> rows,
  ) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        showCheckboxColumn: false,
        dataRowMinHeight: 64,
        dataRowMaxHeight: 80,
        headingRowColor: WidgetStatePropertyAll(
          Theme.of(context).colorScheme.surfaceContainerLow,
        ),
        columns: [
          for (final label in [
            'online_order',
            'online_table',
            'online_status',
            'online_time',
            'online_items',
            'online_total',
          ])
            DataColumn(label: Text(label.tr)),
        ],
        rows: [
          for (final order in rows)
            DataRow(
              onSelectChanged: (_) => controller.showDetail(context, order),
              cells: [
                DataCell(Text('#${order.number}')),
                DataCell(Text(order.table)),
                DataCell(OnlineOrderStatus(order.status)),
                DataCell(
                  OnlineOrderTimestamp(
                    order,
                    key: ValueKey(order.id),
                    zone:
                        controller.service.register.sales.business['timezone']
                            as String?,
                  ),
                ),
                DataCell(Text('${order.quantity}')),
                DataCell(Text(onlineMoney(order.total, order.currency))),
              ],
            ),
        ],
      ),
    ),
  );
}
