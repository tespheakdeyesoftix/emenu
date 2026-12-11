import 'package:flutter/material.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart';
import '../../sales/table/widgets/table_card.dart';
import '../../sales/table/widgets/table_status_label.dart';
import '../../sales/sale/sale_service.dart';
import '../table_plan_models.dart';
import 'table_plan_canvas.dart';
import 'compact_plan_table_card.dart';

class PlanTableCard extends StatelessWidget {
  const PlanTableCard({
    super.key,
    required this.placement,
    required this.table,
    required this.totals,
    required this.now,
    required this.currency,
    required this.status,
    required this.colors,
    this.onTap,
  });
  final TablePlacement placement;
  final Json table, colors;
  final TableSaleTotals totals;
  final DateTime now;
  final String currency, status;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final effectiveColors = {
      ...colors,
      if (placement.backgroundColor != null)
        'vacant': placement.backgroundColor,
    };
    final border = BorderSide(
      color: tableStatusForeground(tableStatusColor(status, effectiveColors))
          .withValues(alpha: .22),
    );
    final round =
        placement.shape == TablePlanShape.circle ||
        placement.shape == TablePlanShape.oval;
    final shape = switch (placement.shape) {
      TablePlanShape.rectangle => RoundedRectangleBorder(side: border),
      TablePlanShape.roundedRectangle => RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: border,
      ),
      TablePlanShape.circle || TablePlanShape.oval => OvalBorder(side: border),
    };
    // Small placements use fewer details, rather than shrinking or stretching
    // the full-sized card's text to match the saved shape.
    if (placement.width < (round ? 220 : 160) ||
        placement.height < (round ? 220 : 144)) {
      return CompactPlanTableCard(
        table: table,
        totals: totals,
        now: now,
        currency: currency,
        status: status,
        colors: effectiveColors,
        shape: shape,
        round: round,
        onTap: onTap,
      );
    }
    return TableCard(
      table: table,
      totals: totals,
      now: now,
      currency: currency,
      status: status,
      configuredColors: effectiveColors,
      onTap: onTap,
      shape: shape,
      contentPadding: round
          ? EdgeInsets.symmetric(
              horizontal: placement.width * .16,
              vertical: placement.height * .16,
            )
          : null,
    );
  }
}

/// Saved geometry only. Every active table omitted by the layout stays reachable.
class SpatialTablePlan extends StatelessWidget {
  const SpatialTablePlan({
    super.key,
    required this.layout,
    required this.tables,
    required this.tableBuilder,
    this.bottomInset = 0,
    this.showAllTables = false,
    this.groupId,
  });
  final TableLayout layout;
  final List<Json> tables;
  final Widget Function(Json, TablePlacement?) tableBuilder;
  final double bottomInset;
  final bool showAllTables;
  final String? groupId;
  @override
  Widget build(BuildContext context) {
    final byId = {for (final table in tables) table['id'] as String: table};
    final visible = layout.copyWith(
      tables: layout.tables.where((t) => byId.containsKey(t.tableId)),
    );
    final placed = visible.tables.map((t) => t.tableId).toSet();
    final unplaced = tables.where((t) => !placed.contains(t['id'])).toList();
    return Column(
      children: [
        Expanded(
          child: showAllTables
              ? GridView.builder(
                  padding: EdgeInsets.only(bottom: bottomInset),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 210,
                    mainAxisExtent:
                        144 *
                        (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
                          1,
                          2,
                        ),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: tables.length,
                  itemBuilder: (_, i) => tableBuilder(tables[i], null),
                )
              : TablePlanCanvas(
                  key: const ValueKey('saved-table-plan'),
                  layout: visible,
                  groupId: groupId,
                  fitWidth: true,
                  bottomInset: bottomInset,
                  tableBuilder: (p) => tableBuilder(byId[p.tableId]!, p),
                ),
        ),
        if (!showAllTables && unplaced.isNotEmpty) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Text('${context.seatingText('table_plan_unplaced')} (${unplaced.length})'),
          ),
          SizedBox(
            height:
                152 *
                (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1, 2),
            child: ListView.separated(
              key: const ValueKey('unplaced-tables'),
              scrollDirection: Axis.horizontal,
              itemCount: unplaced.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) =>
                  SizedBox(width: 210, child: tableBuilder(unplaced[i], null)),
            ),
          ),
        ],
      ],
    );
  }
}
