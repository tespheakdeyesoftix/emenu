import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart';
import '../../../shared/empty_state_widget.dart';
import '../../../shared/mobile_pull_to_refresh.dart';
import '../sale_controller.dart';
import '../sale/sale_service.dart';
import 'widgets/table_card.dart';
import 'order_desk.dart';
import 'widgets/table_elapsed_clock.dart';
import 'widgets/table_status_label.dart';
import '../../table_plan/table_plan_controller.dart';
import '../../table_plan/table_plan_models.dart';
import '../../table_plan/widgets/spatial_table_plan.dart';

class TablePlanView extends GetView<SaleController> {
  const TablePlanView({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final service = controller.service;
    final tables = service.tables;
    return OrderDesk(
      controller: controller,
      tables: LayoutBuilder(
        builder: (context, box) => Obx(() {
          final plan = Get.isRegistered<TablePlanController>()
              ? Get.find<TablePlanController>()
              : null;
          final large = box.maxWidth >= tablePlanBreakpoint;
          // Read an existing observable even on installations without layout support.
          final groupId = service.tableGroupId.value;
          final layouts = large && plan != null && plan.supported.value
              ? plan.groups.toList()
              : const <TablePlanGroup>[];
          return MobilePullToRefresh(
            onRefresh: () async {
              if (service.busy.value || controller.openingTable.value) return;
              await service.register.refreshRegister();
              if (context.mounted) await plan?.refreshDisplay();
            },
            scrollable: tables.isNotEmpty || layouts.isNotEmpty,
            child: GroupedTableCards(
              showAllTables: controller.tablePlanGrid.value,
              showStatusLegend: controller.showTableStatusLegend.value,
              layoutGroups: layouts,
              bottomInset: service.saleTypes.counterTypes.isNotEmpty ? 80 : 0,
              tables: tables,
              totals: service.tableSaleTotals(tables),
              pendingBills: service.pendingTableBills(tables),
              currency: service.currency,
              configuredColors: service.config['table_status_colors'],
              initialGroupId: groupId,
              onGroupChanged: (id) => service.tableGroupId.value = id,
              tableStatus: (table) =>
                  service.tableStatus(table, showBooking: true),
              onTableTap: service.canOpenTable ? controller.openTable : null,
            ),
          );
        }),
      ),
    );
  });
}

class GroupedTableCards extends StatelessWidget {
  const GroupedTableCards({
    super.key,
    required this.tables,
    required this.totals,
    required this.pendingBills,
    required this.currency,
    required this.configuredColors,
    required this.tableStatus,
    this.initialGroupId,
    this.onGroupChanged,
    this.selectedTableId,
    this.onTableTap,
    this.bottomInset = 0,
    this.layoutGroups = const [],
    this.showAllTables = false,
    this.showStatusLegend = true,
  });

  final List<Json> tables;
  final List<TablePlanGroup> layoutGroups;
  final bool showAllTables;
  final double bottomInset;
  final bool showStatusLegend;
  final Map<String, TableSaleTotals> totals;
  final Map<String, List<TablePendingBill>> pendingBills;
  final String currency;
  final Object? configuredColors;
  final String Function(Json) tableStatus;
  final String? initialGroupId;
  final ValueChanged<String>? onGroupChanged;
  final String? selectedTableId;
  final void Function(BuildContext, Json)? onTableTap;

  @override
  Widget build(BuildContext context) {
    if (tables.isEmpty && layoutGroups.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.table_restaurant_outlined,
        title: context.seatingText('no_tables'),
      );
    }
    final colors = configuredColors;
    final configured = colors is Map ? jsonObject(colors) : <String, dynamic>{};
    final groups = <String, String>{
      for (final group in layoutGroups) group.id: group.name,
      for (final table in tables)
        table['group_id'] as String? ?? '':
            table['group_name'] as String? ?? context.seatingText('tables'),
    };
    final groupIds = groups.keys.toList();
    final initialIndex = groupIds.indexOf(initialGroupId ?? groupIds.first);
    return DefaultTabController(
      key: ValueKey(groups.keys.join('|')),
      initialIndex: initialIndex < 0 ? 0 : initialIndex,
      length: groups.length,
      child: LayoutBuilder(
        builder: (context, box) {
          final scrollHeader = box.maxWidth < 600;
          final padding = EdgeInsets.fromLTRB(
            24,
            scrollHeader ? 0 : 16,
            24,
            !showAllTables && layoutGroups.any((g) => g.layout != null)
                ? 0
                : 24,
          );
          final headerWidth = box.deflate(padding).maxWidth;
          final tabs = DefaultTabController.of(context);
          final summary = showStatusLegend
              ? AnimatedBuilder(
                  animation: tabs,
                  builder: (context, _) =>
                      _statusSummary(groupIds[tabs.index], configured),
                )
              : null;
          final Widget header;
          if (groups.length == 1) {
            header = summary ?? const SizedBox.shrink();
          } else {
            final groupTabs = _groupTabs(context, groups, groupIds);
            header = summary == null
                ? groupTabs
                : headerWidth < tablePlanBreakpoint
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 14,
                    children: [groupTabs, summary],
                  )
                : Row(
                    spacing: 16,
                    children: [
                      Expanded(child: groupTabs),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: headerWidth * .7),
                        child: summary,
                      ),
                    ],
                  );
          }
          final showHeader = showStatusLegend || groups.length > 1;
          final pages = TableElapsedClock(
            builder: (context, now) => TabBarView(
              children: [
                for (final id in groupIds)
                  _groupGrid(context, id, configured, now),
              ],
            ),
          );
          return _TableGroupTabSync(
            groupIds: groupIds,
            onGroupChanged: onGroupChanged,
            child: Padding(
              padding: padding,
              child: scrollHeader
                  ? NestedScrollView(
                      headerSliverBuilder: (_, _) => showHeader
                          ? [
                              SliverPadding(
                                padding: const EdgeInsets.only(
                                  top: 16,
                                  bottom: 14,
                                ),
                                sliver: SliverToBoxAdapter(child: header),
                              ),
                            ]
                          : [],
                      body: pages,
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 14,
                      children: [
                        if (showHeader) header,
                        Expanded(child: pages),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget _groupTabs(
    BuildContext context,
    Map<String, String> groups,
    List<String> groupIds,
  ) => TabBar(
    isScrollable: true,
    tabAlignment: TabAlignment.start,
    tabs: [
      for (final group in groups.entries)
        Tab(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(group.value),
              Badge(
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest,
                textColor: Theme.of(context).colorScheme.onSurfaceVariant,
                label: Text(
                  '${tables.where((table) => (table['group_id'] ?? '') == group.key).length}',
                ),
              ),
            ],
          ),
        ),
    ],
  );

  Widget _statusSummary(String group, Json configured) {
    final counts = {for (final status in tableStatusColors.keys) status: 0};
    for (final table in tables.where(
      (row) => (row['group_id'] ?? '') == group,
    )) {
      final status = tableStatus(table);
      // Vacant/booked describe tables; active statuses count individual bills,
      // even when several statuses share a table with one priority color.
      if (status == 'vacant' || status == 'booked') {
        counts[status] = counts[status]! + 1;
      }
      for (final bill
          in pendingBills[table['id']] ?? const <TablePendingBill>[]) {
        final billStatus = switch (bill.status) {
          'submitted' || 'open' => 'occupied',
          'bill_requested' => 'bill_requested',
          _ => 'hold',
        };
        counts[billStatus] = counts[billStatus]! + 1;
      }
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 14,
        children: [
          for (final status in tableStatusColors.keys)
            TableStatusLabel(
              status,
              tableStatusColor(status, configured),
              count: counts[status]!,
            ),
        ],
      ),
    );
  }

  Widget _groupGrid(
    BuildContext context,
    String group,
    Json configured,
    DateTime now,
  ) {
    final visible = tables
        .where((row) => (row['group_id'] ?? '') == group)
        .toList();
    final tap = onTableTap;
    final layout = layoutGroups.where((g) => g.id == group).firstOrNull?.layout;
    if (layout != null) {
      return SpatialTablePlan(
        groupId: group,
        showAllTables: showAllTables,
        key: ValueKey('spatial-$group'),
        layout: layout,
        tables: visible,
        bottomInset: bottomInset,
        tableBuilder: (table, placement) => Obx(() {
          final value =
              totals[table['id']] ??
              (guests: 0, amount: 0, pendingBills: 0, openedAt: null);
          final status = tableStatus(table);
          if (placement != null) {
            return PlanTableCard(
              placement: placement,
              table: table,
              totals: value,
              now: now,
              currency: currency,
              status: status,
              colors: configured,
              onTap: tap == null ? null : () => tap(context, table),
            );
          }
          return TableCard(
            table: table,
            totals: value,
            now: now,
            currency: currency,
            status: status,
            configuredColors: configured,
            onTap: tap == null ? null : () => tap(context, table),
          );
        }),
      );
    }
    return GridView.builder(
      key: PageStorageKey(group),
      padding: EdgeInsets.only(bottom: bottomInset),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 210,
        mainAxisExtent:
            144 * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1, 2),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final table = visible[index];
        return TableCard(
          table: table,
          totals:
              totals[table['id']] ??
              (guests: 0, amount: 0, pendingBills: 0, openedAt: null),
          now: now,
          currency: currency,
          status: tableStatus(table),
          configuredColors: configured,
          selected: table['id'] == selectedTableId,
          onTap: tap == null ? null : () => tap(context, table),
        );
      },
    );
  }
}

class _TableGroupTabSync extends StatefulWidget {
  const _TableGroupTabSync({
    required this.groupIds,
    required this.onGroupChanged,
    required this.child,
  });

  final List<String> groupIds;
  final ValueChanged<String>? onGroupChanged;
  final Widget child;

  @override
  State<_TableGroupTabSync> createState() => _TableGroupTabSyncState();
}

class _TableGroupTabSyncState extends State<_TableGroupTabSync> {
  TabController? _controller;
  late int _lastIndex;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = DefaultTabController.of(context);
    if (!identical(controller, _controller)) {
      _controller?.removeListener(_handleTabChange);
      _controller = controller;
      _lastIndex = controller.index;
      controller.addListener(_handleTabChange);
    }
  }

  void _handleTabChange() {
    final controller = _controller;
    if (controller == null || controller.indexIsChanging) return;
    if (controller.index == _lastIndex) return;
    _lastIndex = controller.index;
    widget.onGroupChanged?.call(widget.groupIds[controller.index]);
  }

  @override
  void dispose() {
    _controller?.removeListener(_handleTabChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
