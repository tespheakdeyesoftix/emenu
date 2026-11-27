import 'dart:math';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/currency_format.dart';
import '../../core/register_history_scope.dart';
import '../../shared/empty_state_widget.dart';
import '../sales/table/widgets/table_status_label.dart' show tableStatusColor;
import '../sales/sale/sale_history_entry.dart';
import 'sale_list_controller.dart';
import 'widgets/sale_detail_dialog_widget.dart';

class SaleListScreen extends GetView<SaleListController> {
  const SaleListScreen({super.key});
  @override
  Widget build(BuildContext context) => GetX<SaleListController>(
    autoRemove: false,
    initState: (_) => controller.start(),
    dispose: (state) => state.controller?.stop(),
    builder: (controller) => _buildHistory(context, controller),
  );
  Widget _buildHistory(BuildContext context, SaleListController controller) {
    final service = controller.service;
    service.revision.value;
    final registerScope = service.scope;
    if (registerScope == null) {
      final needsShift =
          service.register.snapshot.value != null &&
          service.register.config['cashier_shift_enabled'] == true;
      return EmptyStateWidget(
        icon: Icons.schedule,
        title:
            (needsShift ? 'CASHIER_SHIFT_REQUIRED' : 'WORKING_DAY_REQUIRED').tr,
      );
    }
    final business = historyObject(service.register.context['business']);
    final zone = tz.getLocation(business['timezone'] as String);
    final colors = Theme.of(context).colorScheme;
    final configured = historyObject(
      service.register.config['table_status_colors'],
    );
    final statusColors = {
      SaleHistoryStatus.all: colors.onSurfaceVariant,
      SaleHistoryStatus.submitted: tableStatusColor('occupied', configured),
      SaleHistoryStatus.hold: tableStatusColor('hold', configured),
      SaleHistoryStatus.billRequested: tableStatusColor(
        'bill_requested',
        configured,
      ),
      SaleHistoryStatus.closed: colors.primary,
      SaleHistoryStatus.voided: colors.error,
    };
    final rows = service.rows;
    final filtered = controller.tab.value == SaleHistoryStatus.all
        ? rows
        : rows.where((row) => row.status == controller.tab.value).toList();
    final partial = service.partial;
    final loading = service.loading;
    final preferredCards = controller.cards.value;

    return LayoutBuilder(
      builder: (context, screen) {
        final cards = preferredCards ?? (screen.maxWidth < 900);
        return Padding(
          padding: EdgeInsets.all(screen.maxWidth < 600 ? 12 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      (registerScope.period == RegisterHistoryPeriod.shift
                              ? 'sales_current_shift'
                              : 'sales_current_day')
                          .tr,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'refresh'.tr,
                    onPressed: service.refresh,
                    icon: const Icon(Icons.refresh),
                  ),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: false,
                        icon: const Icon(Icons.table_rows_outlined),
                        tooltip: 'sales_table_view'.tr,
                      ),
                      ButtonSegment(
                        value: true,
                        icon: const Icon(Icons.grid_view_outlined),
                        tooltip: 'sales_card_view'.tr,
                      ),
                    ],
                    selected: {cards},
                    onSelectionChanged: (choice) =>
                        controller.cards.value = choice.single,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 8,
                  children: [
                    for (final tab in SaleHistoryStatus.values)
                      ChoiceChip(
                        selected: controller.tab.value == tab,
                        showCheckmark: false,
                        selectedColor: Color.alphaBlend(
                          statusColors[tab]!.withValues(alpha: .12),
                          colors.surface,
                        ),
                        onSelected: (_) => controller.tab.value = tab,
                        label: _TabTotal(
                          tab: tab,
                          rows: rows,
                          currency: business['currency'] as String,
                          color: statusColors[tab]!,
                        ),
                      ),
                  ],
                ),
              ),
              if (partial)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'sales_partial'.tr,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (service.loadingServer)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('sales_loading_server'.tr),
                ),
              const SizedBox(height: 12),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : filtered.isEmpty
                    ? EmptyStateWidget(
                        icon: Icons.receipt_long_outlined,
                        title:
                            (controller.tab.value == SaleHistoryStatus.all
                                    ? 'no_sales'
                                    : 'sales_no_status')
                                .tr,
                      )
                    : cards
                    ? _SalesCards(
                        rows: filtered,
                        zone: zone,
                        statusColors: statusColors,
                        onOpen: (entry) =>
                            controller.open(context, entry, zone),
                      )
                    : _SalesTable(
                        rows: filtered,
                        zone: zone,
                        statusColors: statusColors,
                        onOpen: (entry) =>
                            controller.open(context, entry, zone),
                        controller: controller.tableScroll,
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TabTotal extends StatelessWidget {
  const _TabTotal({
    required this.tab,
    required this.rows,
    required this.currency,
    required this.color,
  });

  final SaleHistoryStatus tab;
  final List<SaleHistoryEntry> rows;
  final String currency;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final totals = salesHistoryTotals(rows, tab);
    final amounts = totals.keys.toList()..sort();
    final count = tab == SaleHistoryStatus.all
        ? rows.length
        : rows.where((row) => row.status == tab).length;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${tab.label.tr} · $count', style: TextStyle(color: color)),
          Text(
            '${tab == SaleHistoryStatus.all ? "${'sales_net'.tr} " : ''}'
            '${amounts.isEmpty ? 0.toMinorCurrency(currency) : amounts.map((code) => (totals[code]!).toMinorCurrency(code)).join(' · ')}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _SalesCards extends StatelessWidget {
  const _SalesCards({
    required this.rows,
    required this.zone,
    required this.statusColors,
    required this.onOpen,
  });

  final List<SaleHistoryEntry> rows;
  final tz.Location zone;
  final Map<SaleHistoryStatus, Color> statusColors;
  final ValueChanged<SaleHistoryEntry> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final columns = min(4, max(1, (size.maxWidth / 310).floor()));
      final style = Theme.of(context).textTheme;
      return GridView.builder(
        itemCount: rows.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent:
              166 * max(1, MediaQuery.textScalerOf(context).scale(1)),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemBuilder: (context, index) {
          final entry = rows[index];
          return Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onOpen(entry),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _Cell(
                            entry.displayReference,
                            style: style.titleSmall,
                          ),
                        ),
                        Flexible(
                          child: _Cell(
                            entry.amount.toMinorCurrency(entry.currency),
                            style: style.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    _Cell(
                      salesActivityLabel(context, entry.activity, zone),
                      style: style.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    _Cell(
                      entry.table ?? 'counter'.tr,
                      style: style.titleMedium,
                    ),
                    if (entry.customer case final customer?) _Cell(customer),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: _HistoryStatus(
                            entry,
                            color: statusColors[entry.status]!,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _Cell(
                          '${entry.quantity} ${'sales_items'.tr}',
                          style: style.bodySmall,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}

class _SalesTable extends StatelessWidget {
  const _SalesTable({
    required this.rows,
    required this.zone,
    required this.statusColors,
    required this.onOpen,
    required this.controller,
  });

  final List<SaleHistoryEntry> rows;
  final tz.Location zone;
  final Map<SaleHistoryStatus, Color> statusColors;
  final ValueChanged<SaleHistoryEntry> onOpen;
  final ScrollController controller;

  static const _widths = [2, 3, 2, 3, 3, 1, 2];

  Widget _columns(List<Widget> cells) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Row(
      spacing: 10,
      children: [
        for (var i = 0; i < cells.length; i++)
          Expanded(flex: _widths[i], child: cells[i]),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, size) => Scrollbar(
        controller: controller,
        thumbVisibility: size.maxWidth < 940,
        child: SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: max(940, size.maxWidth),
            height: size.maxHeight,
            child: Material(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  ColoredBox(
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: _columns([
                      for (final key in const [
                        'sales_reference',
                        'sales_time',
                        'table',
                        'customer',
                        'sales_status',
                        'sales_items',
                        'total',
                      ])
                        _Cell(key.tr, style: theme.textTheme.labelLarge),
                    ]),
                  ),
                  Expanded(
                    child: ListView.separated(
                      primary: false,
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final entry = rows[index];
                        return InkWell(
                          onTap: () => onOpen(entry),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 58),
                            child: _columns([
                              _Cell(
                                entry.displayReference,
                                style: theme.textTheme.titleSmall,
                              ),
                              _Cell(
                                salesActivityLabel(
                                  context,
                                  entry.activity,
                                  zone,
                                ),
                              ),
                              _Cell(entry.table ?? 'counter'.tr),
                              _Cell(entry.customer ?? '—'),
                              _HistoryStatus(
                                entry,
                                color: statusColors[entry.status]!,
                              ),
                              _Cell('${entry.quantity}'),
                              _Cell(
                                entry.amount.toMinorCurrency(entry.currency),
                                style: theme.textTheme.titleSmall,
                              ),
                            ]),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryStatus extends StatelessWidget {
  const _HistoryStatus(this.entry, {required this.color});

  final SaleHistoryEntry entry;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final syncStatus =
        entry.sync?.status ??
        entry.orderSyncStatus ??
        (entry.serverOnly ? 'synced' : null);
    final syncIndicator = switch (syncStatus) {
      'synced' => (Icons.cloud_done_outlined, theme.colorScheme.primary),
      'pending' => (Icons.cloud_upload_outlined, theme.colorScheme.tertiary),
      'attention' => (Icons.error_outline, theme.colorScheme.error),
      _ => null,
    };
    final details = [
      if (entry.carryover) 'sales_carryover'.tr,
      if (entry.reversalStatus case final status?) status.tr,
      if (entry.sync case final sync?
          when sync.status != 'synced' && sync.status != entry.reversalStatus)
        sync.status.tr,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          spacing: 6,
          children: [
            Flexible(
              child: _Cell(
                entry.status.label.tr,
                style: theme.textTheme.labelLarge?.copyWith(color: color),
              ),
            ),
            if (syncIndicator case (final icon, final iconColor))
              Tooltip(
                message: syncStatus!.tr,
                child: Icon(icon, color: iconColor, size: 18),
              ),
          ],
        ),
        if (details.isNotEmpty)
          _Cell(details.join(' · '), style: theme.textTheme.bodySmall),
      ],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
}
