import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../sale/sale_history_entry.dart';
import '../sale_controller.dart';
import 'order_desk_history.dart';
import 'pending_order_inbox.dart';

class PendingOrdersButton extends GetView<SaleController> {
  const PendingOrdersButton({super.key});

  Future<void> _choose(BuildContext context, OrderDeskData data) async {
    final source = data.history.service;
    final generation = source.generation;
    final selected = await showDialog<(SaleHistoryEntry, tz.Location)>(
      context: context,
      builder: (dialog) {
        final content = Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'table_pending_bills'.tr,
                      style: Theme.of(dialog).textTheme.titleLarge,
                    ),
                  ),
                  CloseButton(onPressed: () => Navigator.pop(dialog)),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: OrderDeskData.watch(
                data.history,
                PendingOrderInbox(
                  controller: controller,
                  deliveryOnly: false,
                  bottomInset: 12,
                  onPick: (bill, zone) => Navigator.pop(dialog, (bill, zone)),
                ),
              ),
            ),
          ],
        );
        if (MediaQuery.sizeOf(dialog).width < 600) {
          return Dialog.fullscreen(child: SafeArea(child: content));
        }
        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880, maxHeight: 700),
            child: content,
          ),
        );
      },
    );
    if (selected == null || !context.mounted || !source.isCurrent(generation)) {
      return;
    }
    await data.openBill(context, controller, selected.$1, selected.$2);
  }

  @override
  Widget build(BuildContext context) {
    final data = OrderDeskData.of(context);
    final count = data.bills.length;
    return IconButton(
      tooltip: '${'table_pending_bills'.tr} · $count',
      icon: Badge(
        label: Text(data.loading && count == 0 ? '…' : '$count'),
        child: const Icon(Icons.pending_actions_outlined),
      ),
      onPressed: () => _choose(context, data),
    );
  }
}
