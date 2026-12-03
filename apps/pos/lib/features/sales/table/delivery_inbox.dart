import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../shared/mobile_pull_to_refresh.dart';
import '../../../shared/network_cached_image_widget.dart';
import '../sale/sale_history_entry.dart';
import 'pending_bill_row.dart';

class DeliveryInbox extends StatefulWidget {
  const DeliveryInbox({
    super.key,
    required this.onRefresh,
    required this.companies,
    required this.bills,
    required this.loading,
    required this.partial,
    required this.bottomInset,
    required this.onCreate,
    required this.cards,
    required this.onViewChanged,
    required this.billBuilder,
  });

  final RefreshCallback onRefresh;
  final List<Json> companies;
  final List<SaleHistoryEntry> bills;
  final bool loading, partial;
  final double bottomInset;
  final ValueChanged<String?>? onCreate;
  final bool cards;
  final ValueChanged<bool> onViewChanged;
  final Widget Function(SaleHistoryEntry bill, String company) billBuilder;

  @override
  State<DeliveryInbox> createState() => _DeliveryInboxState();
}

class _DeliveryInboxState extends State<DeliveryInbox> {
  String? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = {for (final c in widget.companies) c['id'] as String: c};
    final names = {
      for (final c in active.entries) c.key: c.value['name'] as String,
    };
    final groups = <String, List<SaleHistoryEntry>>{};
    for (final bill in widget.bills) {
      final id = bill.data['delivery_company'] as String? ?? '';
      (groups[id] ??= []).add(bill);
      names.putIfAbsent(
        id,
        () =>
            bill.data['delivery_company_name'] as String? ??
            (id.isEmpty ? 'order_other_company'.tr : id),
      );
    }
    final current = names.containsKey(selected) ? selected : null;
    final rows = current == null
        ? widget.bills
        : groups[current] ?? const <SaleHistoryEntry>[];
    final options = <String?>[null, ...names.keys];
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: colors.outlineVariant),
    );

    Widget companyOption(String? id) {
      final count = id == null ? widget.bills.length : groups[id]?.length ?? 0;
      return Row(
        spacing: 10,
        children: [
          SizedBox.square(
            dimension: 30,
            child: id == null
                ? Icon(
                    Icons.dashboard_outlined,
                    size: 20,
                    color: colors.onSurfaceVariant,
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: NetworkCachedImageWidget(
                      imageUrl: active[id]?['logo_url'] as String?,
                      fit: BoxFit.contain,
                      fallback: const Icon(
                        Icons.local_shipping_outlined,
                        size: 20,
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: Text(
              id == null ? 'delivery_all_companies'.tr : names[id]!,
              style: theme.textTheme.titleSmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            '$count',
            style: theme.textTheme.labelLarge?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final sidebar = box.maxWidth >= 1080;
        final viewSwitch = BillViewSwitch(
          cards: widget.cards,
          onChanged: widget.onViewChanged,
          compact: box.maxWidth < 800,
        );
        final rail = Material(
          color: colors.surface,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.all(8),
            itemCount: options.length + 1,
            separatorBuilder: (_, i) => SizedBox(height: i == 0 ? 8 : 4),
            itemBuilder: (_, i) {
              if (i == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 2),
                  child: Text(
                    'delivery_companies'.tr,
                    style: theme.textTheme.titleSmall,
                  ),
                );
              }
              final id = options[i - 1];
              return Semantics(
                selected: id == current,
                button: true,
                child: Material(
                  color: id == current
                      ? colors.surfaceContainerHighest
                      : colors.surface,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() => selected = id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      child: companyOption(id),
                    ),
                  ),
                ),
              );
            },
          ),
        );
        final canCreate = current == null
            ? active.isNotEmpty
            : active.containsKey(current);
        final title = current == null
            ? 'pending_deliveries'.tr
            : names[current]!;
        final queueHeading = Text(
          '$title · ${rows.length}',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        );
        final create = FilledButton.icon(
          onPressed: widget.onCreate == null
              ? null
              : () => widget.onCreate!(current),
          icon: const Icon(Icons.add, size: 18),
          label: Text('order_new_delivery'.tr),
        );
        final queue = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!sidebar) ...[
              PopupMenuButton<String?>(
                tooltip: 'choose_delivery_company'.tr,
                position: PopupMenuPosition.under,
                // A null popup result also means dismissal, so select in the item callback.
                itemBuilder: (_) => [
                  for (final id in options)
                    PopupMenuItem<String?>(
                      onTap: () => setState(() => selected = id),
                      child: SizedBox(width: 240, child: companyOption(id)),
                    ),
                ],
                child: Container(
                  decoration: ShapeDecoration(
                    color: colors.surface,
                    shape: shape,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(child: companyOption(current)),
                      const Icon(Icons.expand_more),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: box.maxWidth < 600
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 8,
                      children: [
                        queueHeading,
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [viewSwitch, if (canCreate) create],
                        ),
                      ],
                    )
                  : Row(
                      spacing: 12,
                      children: [
                        Expanded(child: queueHeading),
                        viewSwitch,
                        if (canCreate) create,
                      ],
                    ),
            ),
            if (widget.loading) const LinearProgressIndicator(),
            if (widget.partial)
              Text('sales_partial'.tr, style: theme.textTheme.bodySmall),
            Expanded(
              child: Material(
                color: colors.surface,
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: MobilePullToRefresh(
                  onRefresh: widget.onRefresh,
                  scrollable: rows.isNotEmpty,
                  child: rows.isEmpty
                      ? Center(
                          child: widget.loading
                              ? const SizedBox.shrink()
                              : Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.inbox_outlined,
                                      color: colors.onSurfaceVariant,
                                      size: 30,
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      (names.isEmpty
                                              ? 'no_delivery_companies'
                                              : 'order_no_pending')
                                          .tr,
                                    ),
                                  ],
                                ),
                        )
                      : LayoutBuilder(
                          builder: (_, bounds) {
                            Widget billAt(int index) {
                              final row = rows[index];
                              return widget.billBuilder(
                                row,
                                names[row.data['delivery_company'] ?? '']!,
                              );
                            }

                            const gap = 12.0;
                            final columns = widget.cards
                                ? ((bounds.maxWidth - 24 + gap) / (320 + gap))
                                      .floor()
                                      .clamp(1, 6)
                                      .toInt()
                                : 1;
                            final list = ListView.builder(
                              key: ValueKey((current, widget.cards)),
                              padding: widget.cards
                                  ? EdgeInsets.fromLTRB(
                                      12,
                                      12,
                                      12,
                                      widget.bottomInset,
                                    )
                                  : EdgeInsets.only(bottom: widget.bottomInset),
                              itemCount: (rows.length + columns - 1) ~/ columns,
                              itemBuilder: (_, i) {
                                if (columns == 1) return billAt(i);
                                final start = i * columns;
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: gap,
                                  children: [
                                    for (
                                      var j = start;
                                      j < start + columns;
                                      j++
                                    )
                                      Expanded(
                                        child: j < rows.length
                                            ? billAt(j)
                                            : const SizedBox.shrink(),
                                      ),
                                  ],
                                );
                              },
                            );
                            if (widget.cards) return list;
                            final table = Column(
                              children: [
                                const PendingBillHeader(deliveryQueue: true),
                                Expanded(child: list),
                              ],
                            );
                            if (bounds.maxWidth >= 720) return table;
                            return SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(width: 720, child: table),
                            );
                          },
                        ),
                ),
              ),
            ),
          ],
        );
        return Padding(
          padding: EdgeInsets.fromLTRB(
            sidebar ? 22 : 12,
            sidebar ? 20 : 12,
            sidebar ? 22 : 12,
            12,
          ),
          child: sidebar
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 20,
                  children: [
                    SizedBox(width: 248, child: rail),
                    Expanded(child: queue),
                  ],
                )
              : queue,
        );
      },
    );
  }
}
