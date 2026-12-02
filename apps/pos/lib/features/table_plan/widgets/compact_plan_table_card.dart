import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart';
import '../../../helpers/helper.dart';
import '../../sales/sale/sale_service.dart';
import '../../sales/table/widgets/table_elapsed_clock.dart';
import '../../sales/table/widgets/table_status_label.dart';

class CompactPlanTableCard extends StatelessWidget {
  const CompactPlanTableCard({
    super.key,
    required this.table,
    required this.totals,
    required this.now,
    required this.currency,
    required this.status,
    required this.colors,
    required this.shape,
    required this.round,
    this.onTap,
  });

  final Json table, colors;
  final TableSaleTotals totals;
  final DateTime now;
  final String currency, status;
  final ShapeBorder shape;
  final bool round;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final title = tableLabel(table);
    final color = tableStatusColor(status, colors);
    final ink = tableStatusForeground(color);
    final amount = totals.amount.toMinorCurrency(currency);
    final elapsed = totals.openedAt == null
        ? null
        : tableElapsedLabel(totals.openedAt!, now);
    final details = [
      title,
      'table_$status'.tr,
      if (elapsed != null) '${'table_time_open'.tr}: $elapsed',
      '${'table_pending_bills'.tr}: ${totals.pendingBills}',
      '${'guest_cover'.tr}: ${totals.guests}',
      if (status != 'vacant') amount,
    ].join('\n');
    final titleStyle = TextStyle(
      color: ink,
      fontSize: 16,
      height: 1.25,
      fontWeight: FontWeight.w600,
    );
    final detailStyle = TextStyle(color: ink, fontSize: 12, height: 1.25);
    return Tooltip(
      message: details,
      child: Semantics(
        label: details,
        button: onTap != null,
        excludeSemantics: true,
        child: Material(
          color: color,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            customBorder: shape,
            child: LayoutBuilder(
              builder: (context, box) => Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: round
                      ? box.maxWidth * .16
                      : box.maxWidth < 64
                      ? 4
                      : 8,
                  vertical: round
                      ? box.maxHeight * .16
                      : box.maxHeight < 64
                      ? 4
                      : 8,
                ),
                child: LayoutBuilder(
                  builder: (context, content) {
                    final textScale = MediaQuery.textScalerOf(context);
                    final titleHeight = textScale.scale(16) * 1.25;
                    final lineHeight = textScale.scale(12) * 1.25;
                    if (content.maxHeight < titleHeight ||
                        content.maxWidth < 24) {
                      // Only extreme legacy sizes or accessibility scaling need
                      // a uniform fallback; never stretch the glyphs by axis.
                      return FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(title, style: titleStyle),
                      );
                    }
                    final showAmount =
                        status != 'vacant' &&
                        content.maxHeight >= titleHeight + lineHeight + 4;
                    final showHeader =
                        content.maxWidth >= 64 &&
                        content.maxHeight >= titleHeight + 2 * lineHeight + 12;
                    return Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (showHeader)
                          SizedBox(
                            height: lineHeight,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    elapsed ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: detailStyle,
                                  ),
                                ),
                                if (totals.pendingBills > 0)
                                  Text(
                                    '${totals.pendingBills}',
                                    style: detailStyle.copyWith(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: Center(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: titleStyle,
                            ),
                          ),
                        ),
                        if (showAmount)
                          Text(
                            amount,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: detailStyle,
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
