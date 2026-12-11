import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../shared/seating_labels.dart';
import '../../../core/currency_format.dart';
import '../../../core/pos_api.dart' show Json;
import '../../../core/pricing.dart' show normalizedQuantity;
import '../../../helpers/helper.dart' show catalogLabel;
import '../sale/sale_history_entry.dart';
import '../sale/widgets/change_sale_type_dialog_widget.dart';
import 'order_filters.dart';

class BillViewSwitch extends StatelessWidget {
  const BillViewSwitch({
    super.key,
    required this.cards,
    required this.onChanged,
    this.compact = false,
  });
  final bool cards, compact;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SegmentedButton<bool>(
      showSelectedIcon: false,
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: scheme.primary,
        selectedForegroundColor: scheme.onPrimary,
      ),
      segments: [
        for (final (value, icon, label) in [
          (false, Icons.table_rows_outlined, 'sales_table_view'.tr),
          (true, Icons.grid_view_outlined, 'sales_card_view'.tr),
        ])
          ButtonSegment(
            value: value,
            icon: Icon(icon),
            tooltip: label,
            label: compact ? null : Text(label),
          ),
      ],
      selected: {cards},
      onSelectionChanged: (values) => onChanged(values.single),
    );
  }
}

class PendingBillHeader extends StatelessWidget {
  const PendingBillHeader({super.key, this.deliveryQueue = false});

  final bool deliveryQueue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: theme.colorScheme.surfaceContainerHigh,
      child: DefaultTextStyle(
        style: theme.textTheme.labelMedium!.copyWith(
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        child: _Columns(
          cells: [
            Text('sales_reference'.tr),
            Text((deliveryQueue ? 'delivery_company' : 'sale_type').tr),
            Text('customer'.tr),
            Text('sales_status'.tr),
            Text('amount'.tr, textAlign: TextAlign.end),
          ],
        ),
      ),
    );
  }
}

class _Columns extends StatelessWidget {
  const _Columns({required this.cells});
  final List<Widget> cells;
  static const widths = [22, 23, 22, 19, 14];
  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      for (int i = 0; i < cells.length; i++)
        Expanded(flex: widths[i], child: cells[i]),
    ],
  );
}

class PendingBillRow extends StatelessWidget {
  const PendingBillRow({
    super.key,
    required this.row,
    required this.typeName,
    required this.company,
    required this.zone,
    required this.statusColor,
    required this.wide,
    this.productLanguage,
    this.deliveryQueue = false,
    required this.onTap,
  });
  final SaleHistoryEntry row;
  final String typeName;
  final String? company;
  final tz.Location zone;
  final Color statusColor;
  final bool wide;
  final bool deliveryQueue;
  final String? productLanguage;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final detail = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final local = MaterialLocalizations.of(context);
    final time = tz.TZDateTime.from(row.activity, zone);
    final stamp =
        '${local.formatShortMonthDay(time)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
    final code = row.data['sale_type'] as String?;
    final ink = orderTypeColor(code, colors.onSurfaceVariant);
    final reference = Text(
      row.displayReference,
      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
    );
    final total = Text(
      row.amount.toMinorCurrency(row.currency),
      textAlign: TextAlign.end,
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    );
    final kind = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 7,
      children: [
        Icon(saleTypeIcon(code), size: 18, color: ink),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                deliveryQueue ? company ?? typeName : typeName,
                style: theme.textTheme.bodyMedium,
              ),
              if (!deliveryQueue && company != null)
                Text(company!, style: detail),
            ],
          ),
        ),
      ],
    );
    final badge = Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: statusColor.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: statusColor,
                shape: BoxShape.circle,
              ),
              child: const SizedBox.square(dimension: 7),
            ),
            Flexible(
              child: Text(
                row.status.label.tr,
                style: theme.textTheme.labelMedium,
              ),
            ),
          ],
        ),
      ),
    );
    final customer = row.customer;
    final table = row.table;
    return Padding(
      padding: EdgeInsets.only(bottom: wide ? 0 : 8),
      child: Material(
        color: colors.surface,
        shape: wide
            ? Border(bottom: BorderSide(color: colors.outlineVariant))
            : RoundedRectangleBorder(
                side: BorderSide(color: colors.outlineVariant),
                borderRadius: BorderRadius.circular(10),
              ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: wide
                ? _Columns(
                    cells: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          reference,
                          Text(stamp, style: detail),
                        ],
                      ),
                      kind,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(customer ?? '—'),
                          if (table != null)
                            Text('${context.seatingText('table')} $table', style: detail),
                        ],
                      ),
                      badge,
                      total,
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 7,
                    children: [
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(child: reference),
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: total,
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 14,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          kind,
                          if (customer != null) Text(customer, style: detail),
                          if (table != null)
                            Text('${context.seatingText('table')} $table', style: detail),
                        ],
                      ),
                      if (productLanguage case final String language)
                        if (row.data['lines'] case final List lines
                            when lines.isNotEmpty)
                          _BillProducts(lines: lines, language: language),
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(child: badge),
                          Expanded(
                            child: Text(
                              stamp,
                              style: detail,
                              textAlign: TextAlign.end,
                            ),
                          ),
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

class _BillProducts extends StatelessWidget {
  const _BillProducts({required this.lines, required this.language});

  final List<dynamic> lines;
  final String language;

  String description(Json line) {
    final product = line['product'];
    final name =
        line['product_name'] as String? ??
        (product is Json ? catalogLabel(product, language: language) : '');
    final portion = line['portion'];
    if (portion is! Json) return name;
    final size = catalogLabel(portion, language: language);
    return const {'', 'normal', 'unit'}.contains(size.toLowerCase())
        ? name
        : '$name - $size';
  }

  @override
  Widget build(BuildContext context) {
    const limit = 5;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        const Divider(height: 8),
        for (final line in lines.take(limit).whereType<Json>())
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  description(line),
                  style: theme.textTheme.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (line['quantity'] case final num qty)
                Text(
                  '×${normalizedQuantity(qty)}',
                  style: theme.textTheme.labelMedium,
                ),
            ],
          ),
        if (lines.length > limit)
          Text(
            'pending_more_items'.trParams({'count': '${lines.length - limit}'}),
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
