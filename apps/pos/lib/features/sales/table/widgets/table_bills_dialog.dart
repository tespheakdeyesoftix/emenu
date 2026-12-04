import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/currency_format.dart';
import '../../../../core/pos_api.dart';
import '../../../../ui/shared_widgets.dart';
import '../../../../shared/detail_dialog.dart';
import '../../sale/sale_history_entry.dart' show displaySaleReference;
import '../../sale/sale_service.dart' show TablePendingBill;
import 'table_elapsed_clock.dart';
import 'table_status_label.dart';

typedef TableBillChoice = ({String? billId, bool startNew});

class TableBillsDialog extends StatelessWidget {
  const TableBillsDialog({
    super.key,
    required this.tableName,
    required this.bills,
    required this.currency,
    required this.configuredColors,
    required this.hasDraft,
    required this.canCreateBill,
    this.activeBillId,
    this.onTapCurrentBill,
    this.onViewServerBill,
    this.canMerge,
    this.onRequestBills,
    this.bookingCard,
  });

  final String tableName;
  final List<TablePendingBill> bills;
  final String currency;
  final Json configuredColors;
  final bool hasDraft, canCreateBill;
  final String? activeBillId;
  final VoidCallback? onTapCurrentBill;
  final void Function(BuildContext, TablePendingBill)? onViewServerBill;
  final bool Function(TablePendingBill)? canMerge;
  final VoidCallback? onRequestBills;
  final Widget? bookingCard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fullScreen = canMerge != null && usesFullScreenDetail(context);
    final dialog = AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      actionsPadding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      title: Row(
        spacing: 12,
        children: [
          CircleAvatar(
            backgroundColor: colors.primaryContainer,
            foregroundColor: colors.onPrimaryContainer,
            child: const Icon(Icons.table_restaurant_outlined, size: 20),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tableName, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  canMerge == null
                      ? '${'table_pending_bills'.tr} · ${bills.length}'
                      : 'table_select_merge_bill'.tr,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (!fullScreen) IconButton(
            tooltip: 'close'.tr,
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: TableElapsedClock(
          builder: (context, now) => Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              ?bookingCard,
              if (hasDraft)
                ListTile(
                  leading: const Icon(Icons.edit_note),
                  title: Text('resume_table_draft'.tr),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.pop<TableBillChoice>(context, (
                    billId: null,
                    startNew: false,
                  )),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: colors.outlineVariant),
                  ),
                ),
              for (final bill in bills)
                _PendingBillCard(
                  bill: bill,
                  currency: currency,
                  configuredColors: configuredColors,
                  now: now,
                  selected: bill.id == activeBillId,
                  onTap: bill.id == activeBillId && onTapCurrentBill != null
                      ? onTapCurrentBill
                      : (canMerge?.call(bill) ?? bill.canResume)
                      ? () => Navigator.pop<TableBillChoice>(context, (
                          billId: bill.id,
                          startNew: false,
                        ))
                      : onViewServerBill == null
                      ? null
                      : () => onViewServerBill!(context, bill),
                ),
            ],
          ),
        ),
      ),
      actions: [
        SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (canMerge == null && onRequestBills != null)
                OutlinedButton.icon(
                  onPressed: bills.any((bill) => bill.status == 'submitted')
                      ? onRequestBills
                      : null,
                  icon: const Icon(Icons.print_outlined),
                  label: Text(
                    'table_request_submitted_bills'.tr,
                    textAlign: TextAlign.center,
                  ),
                ),
              Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text('cancel'.tr),
                    ),
                  ),
                  if (canCreateBill)
                    Expanded(
                      flex: 2,
                      child: RegisterButton(
                        canMerge == null
                            ? 'table_new_bill'
                            : 'table_use_separate_bill',
                        icon: Icons.add_rounded,
                        onPressed: () => Navigator.pop<TableBillChoice>(
                          context,
                          (billId: null, startNew: true),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
    if (fullScreen) {
      return ResponsiveFormDialog(
        title: dialog.title!,
        content: dialog.content!,
        actions: dialog.actions!,
        scrollable: true,
      );
    }
    return dialog;
  }
}

class _PendingBillCard extends StatelessWidget {
  const _PendingBillCard({
    required this.bill,
    required this.currency,
    required this.configuredColors,
    required this.now,
    required this.selected,
    this.onTap,
  });

  final TablePendingBill bill;
  final String currency;
  final Json configuredColors;
  final DateTime now;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (statusLabel, tableStatus) = switch (bill.status) {
      'submitted' => ('sales_submitted', 'occupied'),
      'bill_requested' => ('table_bill_requested', 'bill_requested'),
      'open' => ('open', 'occupied'),
      _ => ('table_hold', 'hold'),
    };
    final statusColor = tableStatusColor(tableStatus, configuredColors);
    final statusInk = tableStatusForeground(statusColor);
    final reference = displaySaleReference(
      bill.id,
      bill.data['document_number'],
    );
    final customer = (bill.data['customer_name'] as String?)?.trim() ?? '';
    final total = bill.data['total_minor'] as int?;
    final cover = bill.data['guest_cover'] as int?;
    final openedAt = bill.openedAt;
    return Material(
      color: selected
          ? colors.surfaceContainerLow
          : colors.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            spacing: 10,
            children: [
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      customer.isEmpty ? reference : customer,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    DefaultTextStyle(
                      style: (theme.textTheme.bodySmall ?? const TextStyle())
                          .copyWith(color: colors.onSurfaceVariant),
                      child: IconTheme(
                        data: IconThemeData(
                          color: colors.onSurfaceVariant,
                          size: 14,
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (customer.isNotEmpty) Text(reference),
                            if (cover != null)
                              _billFact(
                                Icons.person_outline,
                                '$cover',
                                'guest_cover'.tr,
                              ),
                            if (openedAt != null)
                              _billFact(
                                Icons.schedule,
                                tableElapsedLabel(openedAt, now),
                                'table_time_open'.tr,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 4,
                  children: [
                    if (total != null)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          total.toMinorCurrency(
                            bill.data['currency'] as String? ?? currency,
                          ),
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    Container(
                      decoration: ShapeDecoration(
                        color: statusColor,
                        shape: const StadiumBorder(),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      child: Text(
                        statusLabel.tr,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: statusInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 18,
                child: onTap == null
                    ? null
                    : Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _billFact(IconData icon, String value, String label) => Tooltip(
    message: label,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3,
      children: [
        Icon(icon),
        Flexible(child: Text(value, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );
}
