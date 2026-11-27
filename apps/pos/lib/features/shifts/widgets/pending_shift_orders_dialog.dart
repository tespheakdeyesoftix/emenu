import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../register/register_controller.dart';
import '../../sales/sale/sale_history_entry.dart';
import '../../sales/table/widgets/table_status_label.dart';

/// Uses the same pending IDs as the closing warning, including older shifts.
class PendingShiftOrdersDialog extends StatelessWidget {
  const PendingShiftOrdersDialog({
    super.key,
    required this.register,
    required this.pendingIds,
  });

  final RegisterController register;
  final Set<String> pendingIds;

  @override
  Widget build(BuildContext context) => Obx(() {
    final profile = register.installation.value?.profileId;
    final local = {
      for (final bill in register.heldBills)
        if (bill.profileId == profile) bill.id: bill,
    };
    final remote = <String, Json>{};
    for (final table in register.sales.tables) {
      for (final bill in jsonRows(
        table['pending_sales'] ?? table['submitted_sales'],
      )) {
        remote[bill['id'] as String] = {
          ...bill,
          'table_label': table['label'] ?? table['name'] ?? table['code'],
        };
      }
    }
    final ids = {...pendingIds, ...local.keys}.toList();
    final configured = jsonObject(register.config['table_status_colors'] ?? {});
    return AlertDialog(
      title: Text('${'shift_pending_orders'.tr} (${ids.length})'),
      content: SizedBox(
        width: 620,
        height: MediaQuery.sizeOf(context).height * .6,
        child: ListView.separated(
          itemCount: ids.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final id = ids[index];
            final bill = local[id];
            final data = bill == null
                ? remote[id] ?? <String, dynamic>{}
                : decodeHistoryObject(bill.payload);
            final status = switch (data['table_status'] ?? data['status']) {
              'bill_requested' => 'bill_requested',
              'hold' => 'hold',
              _ => 'occupied',
            };
            final color = tableStatusColor(status, configured);
            final amount = data['total_minor'] as int?;
            final currency =
                data['currency'] as String? ?? register.sales.currency;
            return Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('pending-order-$id'),
                onTap: bill == null
                    ? () => showDialog<void>(
                        context: context,
                        builder: (context) => AlertDialog(
                          content: Text('shift_order_other_register'.tr),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context),
                              child: Text('close'.tr),
                            ),
                          ],
                        ),
                      )
                    : () => Navigator.pop(context, id),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(Icons.receipt_long_outlined, color: color),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 6,
                          children: [
                            Text(
                              displaySaleReference(id, data['document_number']),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              [
                                data['table_label'] ?? data['table_code'],
                                data['customer_name'],
                              ].whereType<String>().join(' · '),
                            ),
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              children: [
                                Text(
                                  'table_$status'.tr,
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if (amount != null)
                                  Text(
                                    amount.toMinorCurrency(currency),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                if (bill == null) Text('shift_order_remote'.tr),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('back'.tr),
        ),
      ],
    );
  });
}
