import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/currency_format.dart';
import '../../../../core/pos_api.dart';
import '../../../../helpers/helper.dart';
import '../../sale/sale_service.dart' show TableSaleTotals;
import 'table_elapsed_clock.dart';
import 'table_status_label.dart';

class TableCard extends StatelessWidget {
  const TableCard({
    super.key,
    required this.table,
    required this.totals,
    required this.now,
    required this.currency,
    required this.status,
    required this.configuredColors,
    required this.onTap,
    this.selected = false,
    this.shape,
    this.contentPadding,
  });

  final Json table, configuredColors;
  final TableSaleTotals totals;
  final DateTime now;
  final String currency;
  final String status;
  final VoidCallback? onTap;
  final bool selected;
  final ShapeBorder? shape;
  final EdgeInsets? contentPadding;

  @override
  Widget build(BuildContext context) {
    final color = tableStatusColor(status, configuredColors);
    final ink = tableStatusForeground(color);
    final theme = Theme.of(context);
    final title = tableLabel(table);
    final code = table['code']?.toString();
    final openedAt = totals.openedAt;
    return Semantics(
      value: 'table_$status'.tr,
      selected: selected ? true : null,
      child: Material(
        color: color,
        clipBehavior: Clip.antiAlias,
        shape:
            shape ??
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: selected ? ink : ink.withValues(alpha: .22),
              ),
            ),
        child: InkWell(
          customBorder: shape,
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: contentPadding ?? const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (openedAt != null || totals.pendingBills > 0)
                  Row(
                    spacing: 6,
                    children: [
                      if (openedAt == null)
                        const Spacer()
                      else
                        Expanded(
                          child: Tooltip(
                            message: 'table_time_open'.tr,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  spacing: 4,
                                  children: [
                                    Icon(Icons.schedule, size: 15, color: ink),
                                    Text(
                                      tableElapsedLabel(openedAt, now),
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(color: ink),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (totals.pendingBills > 0)
                        Tooltip(
                          message:
                              '${'table_pending_bills'.tr} · ${totals.pendingBills}',
                          child: Badge(
                            backgroundColor: Colors.red.shade700,
                            textColor: Colors.white,
                            largeSize: 22,
                            label: Text('${totals.pendingBills}'),
                          ),
                        ),
                    ],
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 6,
                    children: [
                      if (code != null && code != title)
                        Text(
                          code,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: ink,
                        ),
                      ),
                    ],
                  ),
                ),
                Row(
                  spacing: 4,
                  children: [
                    Icon(tableStatusIcons[status], size: 18, color: ink),
                    if (status != 'vacant') ...[
                      Tooltip(
                        message: 'guest_cover'.tr,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 3,
                          children: [
                            Icon(Icons.person_outline, size: 16, color: ink),
                            Text(
                              '${totals.guests}',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              totals.amount.toMinorCurrency(currency),
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ] else if (selected)
                      const Spacer(),
                    if (selected)
                      Icon(Icons.check_circle_outline, size: 18, color: ink),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
