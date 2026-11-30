import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import 'delivery_inbox.dart';
import '../sale/sale_history_entry.dart';
import 'order_desk_history.dart';
import 'order_filters.dart';
import 'pending_bill_row.dart';
import '../sale_controller.dart';
import '../sale/sale_service.dart';
import 'widgets/table_status_label.dart';

class PendingOrderInbox extends StatefulWidget {
  const PendingOrderInbox({
    super.key,
    required this.controller,
    required this.deliveryOnly,
    required this.bottomInset,
    required this.newDelivery,
  });
  final SaleController controller;
  final bool deliveryOnly;
  final double bottomInset;
  final ValueChanged<String?> newDelivery;

  @override
  State<PendingOrderInbox> createState() => _PendingOrderInboxState();
}

class _PendingOrderInboxState extends State<PendingOrderInbox> {
  SaleHistoryStatus? status;
  String? type;

  Future<void> open(SaleHistoryEntry row, tz.Location zone) async {
    final controller = widget.controller;
    if (controller.openingTable.value || controller.service.busy.value) return;
    controller.openingTable.value = true;
    try {
      if (row.serverOnly) {
        await OrderDeskData.of(context).history.open(context, row, zone, fromDesk: true);
      } else {
        await controller.service.openPendingOrder(row.id);
      }
    } finally {
      controller.openingTable.value = false;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Obx(() => _inbox(context, box.maxWidth)),
  );

  Widget _inbox(BuildContext context, double width) {
    final data = OrderDeskData.of(context);
    final source = data.history.service;
    final wide = width >= 800;
    final cardGrid = widget.deliveryOnly
        ? widget.controller.deliveryBillCards.value ?? !wide
        : wide && widget.controller.pendingBillCards.value;
    final tableView = !cardGrid && (wide || widget.deliveryOnly);
    final sales = widget.controller.service;
    final types = sales.saleTypes;
    final rows = data.bills;
    final zoneName = sales.business['timezone'] as String?;
    final zone = zoneName == null ? tz.local : tz.getLocation(zoneName);
    final enabled = !widget.controller.openingTable.value && sales.canOpenTable;
    final theme = Theme.of(context);
    final typeNames =
        <String, String>{
          for (final t in types.types) t['code']: t['name'],
          for (final row in rows)
            (row.data['sale_type'] as String? ?? ''):
                row.data['sale_type_name'] as String? ??
                (row.data['sale_type'] == null
                    ? 'order_unspecified_type'.tr
                    : types.typeName(row.data['sale_type'])),
        }.map((code, name) {
          final label = switch (name) {
            'Dine In' || 'Take Away' || 'Pickup' => name.tr,
            'Delivery' => 'order_delivery'.tr,
            _ => name,
          };
          return MapEntry(code, label);
        });

    final configuredColors = historyObject(sales.config['table_status_colors']);
    final productLanguage = tableView
        ? null
        : widget.controller.screenSettings.languageCode(
            Get.locale?.languageCode ?? 'km',
          );
    Widget bill(SaleHistoryEntry row, {String? deliveryCompany}) {
      final code = row.data['sale_type'] as String?;
      final company = row.data['delivery_company'] as String?;
      return PendingBillRow(
        key: ValueKey(row.id),
        row: row,
        typeName: typeNames[code ?? ''] ?? 'order_unspecified_type'.tr,
        deliveryQueue: widget.deliveryOnly,
        company:
            deliveryCompany ??
            (company == null
                ? null
                : row.data['delivery_company_name'] as String? ??
                      types.companyName(company)),
        zone: zone,
        statusColor: tableStatusColor(
          orderStatusKey(row.status),
          configuredColors,
        ),
        wide: tableView,
        productLanguage: productLanguage,
        onTap: enabled ? () => open(row, zone) : null,
      );
    }

    if (widget.deliveryOnly) {
      return DeliveryInbox(
        cards: cardGrid,
        onViewChanged: (cards) =>
            widget.controller.deliveryBillCards.value = cards,
        companies: types.companies,
        bills: rows.where((r) => r.data['sale_type'] == 'delivery').toList(),
        loading: data.loading,
        partial: source.partial,
        bottomInset: widget.bottomInset,
        onCreate: enabled ? widget.newDelivery : null,
        billBuilder: (row, company) => bill(row, deliveryCompany: company),
      );
    }
    final filtered = rows
        .where(
          (r) =>
              (status == null || status == r.status) &&
              (type == null || type == (r.data['sale_type'] ?? '')),
        )
        .toList();
    final children = <Widget>[];
    if (data.loading) {
      children.add(const LinearProgressIndicator());
    }
    if (source.partial) {
      children.add(Text('sales_partial'.tr, style: theme.textTheme.bodySmall));
    }
    children.add(
      OrderFilters(
        rows: rows,
        typeNames: typeNames,
        status: status,
        type: type,
        statusColors: configuredColors,
        onStatus: (value) => setState(() => status = value),
        onType: (value) => setState(() => type = value),
      ),
    );
    children.add(
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          spacing: 12,
          children: [
            Expanded(
              child: Text(
                '${'table_pending_bills'.tr} · ${filtered.length}',
                style: theme.textTheme.titleMedium,
              ),
            ),
            if (wide)
              BillViewSwitch(
                cards: cardGrid,
                onChanged: (cards) =>
                    widget.controller.pendingBillCards.value = cards,
              ),
          ],
        ),
      ),
    );
    if (cardGrid) {
      const gap = 12.0;
      final columns = ((width - 44 + gap) / (320 + gap))
          .floor()
          .clamp(2, 6)
          .toInt();
      for (var start = 0; start < filtered.length; start += columns) {
        children.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: gap,
            children: [
              for (var i = start; i < start + columns; i++)
                Expanded(
                  child: i < filtered.length
                      ? bill(filtered[i])
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        );
      }
    } else {
      if (wide && filtered.isNotEmpty) {
        children.add(const PendingBillHeader());
      }
      children.addAll(filtered.map(bill));
    }
    if (filtered.isEmpty && !data.loading) {
      children.add(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Icon(Icons.receipt_long_outlined, size: 32),
              const SizedBox(height: 8),
              Text((rows.isEmpty ? 'order_no_pending' : 'order_no_matches').tr),
              if (type != null || status != null)
                TextButton(
                  onPressed: () => setState(() {
                    type = null;
                    status = null;
                  }),
                  child: Text('order_clear_filters'.tr),
                ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      key: const PageStorageKey('pending-inbox'),
      padding: EdgeInsets.fromLTRB(
        wide ? 22 : 12,
        12,
        wide ? 22 : 12,
        widget.bottomInset,
      ),
      itemCount: children.length,
      itemBuilder: (_, i) => children[i],
    );
  }
}
