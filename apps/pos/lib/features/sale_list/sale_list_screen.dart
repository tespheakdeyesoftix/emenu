import 'dart:math';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../shared/seating_labels.dart';
import '../../core/currency_format.dart';
import '../../core/register_history_scope.dart';
import '../../shared/empty_state_widget.dart';
import '../../shared/mobile_pull_to_refresh.dart';
import '../sales/table/widgets/table_status_label.dart' show tableStatusColor;
import '../sales/sale/sale_history_entry.dart';
import 'history_browser.dart';
import 'history_controls.dart';
import 'sale_list_controller.dart';
import 'widgets/sale_detail_dialog_widget.dart';

class SaleListScreen extends GetView<SaleListController> {
  const SaleListScreen({super.key, this.layout});
  final Widget Function(
    Widget body, {
    Widget? toolbar,
    Widget? toolbarBottom,
    bool? compactSearchOpen,
    String? scopeLabel,
  })?
  layout;
  @override
  Widget build(BuildContext context) => GetX<SaleListController>(
    autoRemove: false,
    initState: (_) {
      controller.start();
      controller.loadLayout();
    },
    dispose: (state) => state.controller?.stop(),
    builder: (controller) => _buildHistory(context, controller),
  );
  Widget _buildHistory(BuildContext context, SaleListController controller) {
    final service = controller.service;
    if (service.sales.mobileOrderMode) {
      return Center(child: Text('device_mode_order_only'.tr));
    }
    service.revision.value;
    final registerScope = service.scope;
    if (registerScope == null) {
      final needsShift =
          service.register.snapshot.value != null &&
          service.register.config['cashier_shift_enabled'] == true;
      final empty = MobilePullToRefresh(
        onRefresh: service.register.refreshRegister,
        scrollable: false,
        child: EmptyStateWidget(
          icon: Icons.schedule,
          title:
              (needsShift ? 'CASHIER_SHIFT_REQUIRED' : 'WORKING_DAY_REQUIRED')
                  .tr,
        ),
      );
      return layout?.call(empty) ?? empty;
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
      SaleHistoryStatus.closed: Theme.of(context).brightness == Brightness.dark
          ? Colors.tealAccent.shade100
          : Colors.teal.shade800,
      SaleHistoryStatus.voided: colors.error,
    };
    final index = controller.index(zone);
    final criteria = controller.filters.value;
    final keyword = controller.keyword.value;
    final sync = controller.syncFilter.value;
    final sort = controller.sort.value;
    final tab = controller.tab.value;
    final matches = index
        .where((row) => row.matches(keyword, sync, criteria))
        .toList();
    final rows = [for (final row in matches) row.entry];
    final filtered =
        matches
            .where(
              (row) => tab == SaleHistoryStatus.all || row.entry.status == tab,
            )
            .toList()
          ..sort(sort.compare);
    final totalMatches = filtered.length;
    controller.resultCount = totalMatches;
    final limit = controller.limit.value;
    final visibleRows = filtered.take(limit).toList();
    if (visibleRows.any((row) => row.entry.data['history_summary'] == true)) {
      final generation = service.generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (service.isCurrent(generation)) {
          service.loadVisible(visibleRows.map((row) => row.entry));
        }
      });
    }
    final columnLayout = controller.layout.value;
    final columns = columnLayout.order
        .where(columnLayout.visible.contains)
        .toList();
    final partial = service.partial;
    final loading = service.loading;
    final preferredCards = controller.cards.value;
    final searchExpanded = controller.searchExpanded.value;

    return LayoutBuilder(
      builder: (context, screen) {
        final cards = preferredCards ?? (screen.maxWidth < 900);
        final compact =
            screen.maxWidth <
            800 * MediaQuery.textScalerOf(context).scale(14) / 14;
        final compactSearchOpen = compact ? searchExpanded : null;
        if (!loading && totalMatches > limit) {
          // Load another batch if this one fits without scrolling.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) controller.scrollChanged();
          });
        }
        final toolbar = HistoryControls(
          controller,
          index,
          cards: cards,
          compactSearchOpen: compactSearchOpen,
        );
        final summary = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (criteria.count > 0 || sync != HistorySync.all)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 6,
                    children: [
                      if (sync != HistorySync.all)
                        InputChip(
                          label: Text(sync.label.tr),
                          onDeleted: () {
                            controller.syncFilter.value = HistorySync.all;
                            controller.firstPage();
                          },
                        ),
                      if (criteria.dates case final range?)
                        InputChip(
                          label: Text(historyDateRangeLabel(range)),
                          onDeleted: () => controller.applyFilters(
                            HistoryFilters(fields: criteria.fields),
                          ),
                        ),
                      for (final field in criteria.fields.entries)
                        InputChip(
                          label: Text('${context.seatingText(field.key.label)} · ${field.value}'),
                          onDeleted: () => controller.applyFilters(
                            HistoryFilters(
                              dates: criteria.dates,
                              fields: Map.of(criteria.fields)
                                ..remove(field.key),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (criteria.count > 0 || sync != HistorySync.all)
              const SizedBox(height: 6),
            _StatusStrip(
              selected: tab,
              rows: rows,
              currency: business['currency'] as String,
              colors: statusColors,
              onSelected: (choice) {
                controller.tab.value = choice;
                controller.firstPage();
              },
            ),
          ],
        );
        final body = Padding(
          padding: EdgeInsets.all(screen.maxWidth < 600 ? 12 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
              if (service.loadingServer ||
                  (service.readingPages &&
                      visibleRows.any(
                        (row) => row.entry.data['history_summary'] == true,
                      )))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('sales_loading_server'.tr),
                ),
              if (partial || service.loadingServer) const SizedBox(height: 8),
              Expanded(
                child: MobilePullToRefresh(
                  onRefresh: service.refresh,
                  scrollable: !loading && filtered.isNotEmpty,
                  child: loading
                      ? const Center(child: CircularProgressIndicator())
                      : filtered.isEmpty
                      ? EmptyStateWidget(
                          icon: Icons.receipt_long_outlined,
                          title:
                              (keyword.isNotEmpty ||
                                          criteria.count > 0 ||
                                          sync != HistorySync.all
                                      ? 'history_no_matches'
                                      : tab == SaleHistoryStatus.all
                                      ? 'no_sales'
                                      : 'sales_no_status')
                                  .tr,
                        )
                      : cards
                      ? _SalesCards(
                          rows: visibleRows.map((row) => row.entry).toList(),
                          scroll: controller.vertical,
                          zone: zone,
                          statusColors: statusColors,
                          onOpen: (entry) =>
                              controller.open(context, entry, zone),
                        )
                      : _SalesTable(
                          rows: visibleRows,
                          columns: columns,
                          scroll: controller.vertical,
                          zone: zone,
                          statusColors: statusColors,
                          onOpen: (entry) =>
                              controller.open(context, entry, zone),
                          controller: controller.tableScroll,
                        ),
                ),
              ),
            ],
          ),
        );
        final scopeLabel =
            (service.historySelection != null
                    ? 'history_filtered_sales'
                    : registerScope.period == RegisterHistoryPeriod.archive
                    ? 'sales_recent_history'
                    : registerScope.period == RegisterHistoryPeriod.shift
                    ? 'sales_current_shift'
                    : 'sales_current_day')
                .tr;
        return layout?.call(
              body,
              toolbar: toolbar,
              compactSearchOpen: compactSearchOpen,
              toolbarBottom: summary,
              scopeLabel: scopeLabel,
            ) ??
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(scopeLabel),
                toolbar,
                summary,
                Expanded(child: body),
              ],
            );
      },
    );
  }
}

class _StatusStrip extends StatelessWidget {
  const _StatusStrip({
    required this.selected,
    required this.rows,
    required this.currency,
    required this.colors,
    required this.onSelected,
  });
  final SaleHistoryStatus selected;
  final List<SaleHistoryEntry> rows;
  final String currency;
  final Map<SaleHistoryStatus, Color> colors;
  final ValueChanged<SaleHistoryStatus> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const statuses = SaleHistoryStatus.values;
    Widget tile(SaleHistoryStatus status, {required bool compact}) {
      final active = status == selected;
      final (label, amount) = _summary(status);
      final content = Semantics(
        selected: active,
        button: true,
        child: InkWell(
          onTap: () => onSelected(status),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 7,
                  children: [
                    Icon(Icons.circle, size: 7, color: colors[status]),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Tooltip(
                  message: amount,
                  child: Text(
                    amount,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (compact) {
        return Material(
          color: active ? scheme.surfaceContainerHigh : scheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: active ? scheme.primary : scheme.outlineVariant,
              width: active ? 1.5 : 1,
            ),
          ),
          child: content,
        );
      }
      return Ink(
        decoration: BoxDecoration(
          color: active ? scheme.surfaceContainerHigh : null,
          border: Border(
            bottom: BorderSide(
              color: active ? scheme.primary : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: content,
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (box.maxWidth < 840 * scale) {
          final behavior = ScrollConfiguration.of(context);
          return ScrollConfiguration(
            behavior: behavior.copyWith(
              dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
            ),
            child: SingleChildScrollView(
              key: const PageStorageKey('sales-status-cards'),
              scrollDirection: Axis.horizontal,
              primary: false,
              child: Row(
                spacing: 8,
                children: [
                  for (final status in statuses)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: 124 * scale,
                        maxWidth: 230 * scale,
                      ),
                      child: tile(status, compact: true),
                    ),
                ],
              ),
            ),
          );
        }
        return Material(
          color: scheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          child: Row(
            children: [
              for (final status in statuses)
                Expanded(child: tile(status, compact: false)),
            ],
          ),
        );
      },
    );
  }

  (String, String) _summary(SaleHistoryStatus status) {
    final totals = salesHistoryTotals(rows, status);
    final currencies = totals.keys.toList()..sort();
    final count = status == SaleHistoryStatus.all
        ? rows.length
        : rows.where((row) => row.status == status).length;
    final amount = currencies.isEmpty
        ? 0.toMinorCurrency(currency)
        : currencies
              .map((code) => totals[code]!.toMinorCurrency(code))
              .join(' · ');
    return (
      '${status.label.tr} · $count',
      status == SaleHistoryStatus.all ? '${'sales_net'.tr} $amount' : amount,
    );
  }
}

class _SalesCards extends StatelessWidget {
  const _SalesCards({
    required this.scroll,
    required this.rows,
    required this.zone,
    required this.statusColors,
    required this.onOpen,
  });

  final List<SaleHistoryEntry> rows;
  final ScrollController scroll;
  final tz.Location zone;
  final Map<SaleHistoryStatus, Color> statusColors;
  final ValueChanged<SaleHistoryEntry> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final columns = min(4, max(1, (size.maxWidth / 310).floor()));
      final style = Theme.of(context).textTheme;
      return GridView.builder(
        controller: scroll,
        itemCount: rows.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent:
              128 * max(1, MediaQuery.textScalerOf(context).scale(1)),
          crossAxisSpacing: 12,
          mainAxisSpacing: 8,
        ),
        itemBuilder: (context, index) {
          final entry = rows[index];
          return Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onOpen(entry),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                        Expanded(
                          child: _Cell(
                            entry.amount.toMinorCurrency(entry.currency),
                            align: TextAlign.right,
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
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: _Cell(
                            entry.table ?? 'counter'.tr,
                            style: style.titleSmall,
                          ),
                        ),
                        if (entry.customer case final customer?)
                          Expanded(
                            child: _Cell(customer, align: TextAlign.end),
                          ),
                      ],
                    ),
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
                          entry.data['history_summary'] == true
                              ? '…'
                              : '${entry.quantity} ${'sales_items'.tr}',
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
    required this.scroll,
    required this.columns,
    required this.rows,
    required this.zone,
    required this.statusColors,
    required this.onOpen,
    required this.controller,
  });

  final List<HistoryRow> rows;
  final List<HistoryColumn> columns;
  final tz.Location zone;
  final Map<SaleHistoryStatus, Color> statusColors;
  final ValueChanged<SaleHistoryEntry> onOpen;
  final ScrollController controller, scroll;
  double get minWidth =>
      28 +
      columns.fold(0.0, (sum, c) => sum + c.width) +
      10 * (columns.length - 1);

  Widget _value(BuildContext context, HistoryRow row, HistoryColumn c) {
    final entry = row.entry;
    String money(int? value) => value?.toMinorCurrency(entry.currency) ?? '—';
    String date(DateTime? value) =>
        value == null ? '—' : salesActivityLabel(context, value, zone);
    if (c == HistoryColumn.status) {
      return _HistoryStatus(entry, color: statusColors[entry.status]!);
    }
    final text = switch (c) {
      HistoryColumn.reference => entry.displayReference,
      HistoryColumn.activity => date(entry.activity),
      HistoryColumn.type => row.type,
      HistoryColumn.customer => entry.customer ?? '—',
      HistoryColumn.table => entry.table ?? 'counter'.tr,
      HistoryColumn.quantity =>
        entry.data['history_summary'] == true ? '…' : entry.quantity.toString(),
      HistoryColumn.total => money(entry.amount),
      HistoryColumn.subtotal => money(row.subtotal),
      HistoryColumn.tax => money(row.tax),
      HistoryColumn.discount => money(row.discount),
      HistoryColumn.timeIn => date(row.timeIn),
      HistoryColumn.timeOut => date(row.timeOut),
      HistoryColumn.status => throw StateError('Status renders as a badge'),
    };
    return _Cell(
      text,
      align: c.numeric ? TextAlign.end : TextAlign.start,
      style: c == HistoryColumn.reference || c == HistoryColumn.total
          ? Theme.of(context).textTheme.titleSmall
          : null,
    );
  }

  Widget _columns(List<Widget> cells) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Row(
      spacing: 10,
      children: [
        for (var i = 0; i < cells.length; i++)
          Expanded(flex: columns[i].width.toInt(), child: cells[i]),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, size) => Scrollbar(
        controller: controller,
        thumbVisibility: size.maxWidth < minWidth,
        child: SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: max(minWidth, size.maxWidth),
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
                      for (final c in columns)
                        _Cell(
                          context.seatingText(c.label),
                          align: c.numeric ? TextAlign.end : TextAlign.start,
                          style: theme.textTheme.labelLarge,
                        ),
                    ]),
                  ),
                  Expanded(
                    child: ListView.separated(
                      controller: scroll,
                      primary: false,
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final row = rows[index];
                        final entry = row.entry;
                        return InkWell(
                          onTap: () => onOpen(entry),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 58),
                            child: _columns([
                              for (final c in columns) _value(context, row, c),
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
    final background = Color.alphaBlend(
      color.withValues(alpha: .12),
      theme.colorScheme.surface,
    );
    final fg = color.computeLuminance(), bg = background.computeLuminance();
    final readable = (max(fg, bg) + .05) / (min(fg, bg) + .05) >= 4.5
        ? color
        : ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    final syncStatus = historySyncStatus(entry);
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
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: _Cell(
                    entry.status.label.tr,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: readable,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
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
  const _Cell(this.text, {this.style, this.align});
  final TextAlign? align;
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: align,
    style: style,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}
