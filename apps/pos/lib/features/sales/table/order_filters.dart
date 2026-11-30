import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../sale/sale_history_entry.dart';
import '../sale/widgets/change_sale_type_dialog_widget.dart';
import 'order_desk_history.dart';
import 'widgets/table_status_label.dart';

String orderStatusKey(SaleHistoryStatus status) => switch (status) {
  SaleHistoryStatus.hold => 'hold',
  SaleHistoryStatus.billRequested => 'bill_requested',
  _ => 'occupied',
};

Color orderTypeColor(String? code, Color fallback) => switch (code) {
  'delivery' => const Color(0xff2c648a),
  'pickup' => const Color(0xff28746a),
  'take_away' => const Color(0xff986027),
  'dine_in' => const Color(0xff605a84),
  _ => fallback,
};

class OrderFilters extends StatelessWidget {
  const OrderFilters({
    super.key,
    required this.rows,
    required this.typeNames,
    required this.status,
    required this.type,
    required this.statusColors,
    required this.onStatus,
    required this.onType,
  });
  final List<SaleHistoryEntry> rows;
  final Map<String, String> typeNames;
  final Map<String, dynamic> statusColors;
  final SaleHistoryStatus? status;
  final String? type;
  final ValueChanged<SaleHistoryStatus?> onStatus;
  final ValueChanged<String?> onType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusCounts = <SaleHistoryStatus?, int>{};
    final typeCounts = <String?, int>{};
    for (final bill in rows) {
      final code = bill.data['sale_type'] as String? ?? '';
      if (type == null || type == code) {
        statusCounts.update(null, (n) => n + 1, ifAbsent: () => 1);
        statusCounts.update(bill.status, (n) => n + 1, ifAbsent: () => 1);
      }
      if (status == null || status == bill.status) {
        typeCounts.update(null, (n) => n + 1, ifAbsent: () => 1);
        typeCounts.update(code, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth >= 680
                ? 4
                : box.maxWidth >= 270
                ? 2
                : 1;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text('sales_status'.tr, style: theme.textTheme.labelLarge),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in [null, ...pendingOrderStatuses])
                      SizedBox(
                        width: (box.maxWidth - 8 * (columns - 1)) / columns,
                        child: _StatusFilter(
                          label: s == null ? 'all'.tr : s.label.tr,
                          count: statusCounts[s] ?? 0,
                          icon: switch (s) {
                            SaleHistoryStatus.hold =>
                              Icons.pause_circle_outline,
                            SaleHistoryStatus.submitted =>
                              Icons.check_circle_outline,
                            SaleHistoryStatus.billRequested =>
                              Icons.receipt_long_outlined,
                            _ => Icons.inbox_outlined,
                          },
                          color: s == null
                              ? colors.onSurfaceVariant
                              : tableStatusColor(
                                  orderStatusKey(s),
                                  statusColors,
                                ),
                          selected: status == s,
                          onTap: () => onStatus(status == s ? null : s),
                        ),
                      ),
                  ],
                ),
                const Divider(height: 12),
                if (box.maxWidth < 560)
                  DropdownButtonFormField<String?>(
                    key: ValueKey(type),
                    initialValue: typeNames.containsKey(type) ? type : null,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'sale_type'.tr,
                      isDense: true,
                    ),
                    items: [
                      for (final code in [null, ...typeNames.keys])
                        DropdownMenuItem(
                          value: code,
                          child: Row(
                            spacing: 8,
                            children: [
                              Icon(
                                code == null
                                    ? Icons.apps_rounded
                                    : saleTypeIcon(code),
                                size: 17,
                                color: orderTypeColor(
                                  code,
                                  colors.onSurfaceVariant,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  code == null ? 'all'.tr : typeNames[code]!,
                                ),
                              ),
                              Text(
                                '${typeCounts[code] ?? 0}',
                                style: theme.textTheme.labelLarge,
                              ),
                            ],
                          ),
                        ),
                    ],
                    onChanged: onType,
                  )
                else ...[
                  Text('sale_type'.tr, style: theme.textTheme.labelLarge),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final code in [null, ...typeNames.keys])
                        ChoiceChip(
                          showCheckmark: false,
                          avatar: Icon(
                            code == null
                                ? Icons.apps_rounded
                                : saleTypeIcon(code),
                            size: 16,
                            color: type == code
                                ? colors.onPrimary
                                : orderTypeColor(code, colors.onSurfaceVariant),
                          ),
                          selected: type == code,
                          selectedColor: colors.primary,
                          backgroundColor: colors.surface,
                          side: BorderSide(
                            color: type == code
                                ? colors.primary
                                : colors.outlineVariant,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(7),
                          ),
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              Flexible(
                                child: Text(
                                  code == null ? 'all'.tr : typeNames[code]!,
                                  style: TextStyle(
                                    color: type == code
                                        ? colors.onPrimary
                                        : colors.onSurface,
                                  ),
                                ),
                              ),
                              Text(
                                '${typeCounts[code] ?? 0}',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: type == code
                                      ? colors.onPrimary
                                      : colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          onSelected: (_) => onType(type == code ? null : code),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _StatusFilter extends StatelessWidget {
  const _StatusFilter({
    required this.label,
    required this.count,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final int count;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? Color.alphaBlend(color.withValues(alpha: .10), colors.surface)
            : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected ? colors.onSurface : colors.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Row(
              spacing: 8,
              children: [
                Icon(icon, size: 19, color: color),
                Expanded(child: Text(label, style: theme.textTheme.labelLarge)),
                Text(
                  '$count',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
