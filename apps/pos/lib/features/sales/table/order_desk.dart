import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart' show Json;
import '../../../shared/detail_dialog.dart' show usesFullScreenDetail;
import '../sale/widgets/change_sale_type_dialog_widget.dart';
import '../sale/widgets/select_delivery_company_dialog_widget.dart';
import '../sale_controller.dart';
import '../sale/sale_service.dart';
import 'pending_order_inbox.dart';
import 'order_desk_history.dart';

class OrderDesk extends StatelessWidget {
  const OrderDesk({super.key, required this.controller, required this.tables});

  final SaleController controller;
  final Widget tables;

  Future<void> _chooseOrderType(BuildContext context, List<Json> types) async {
    final sales = controller.service;
    final profile = sales.installation.value?.profileId;
    final actor = sales.operator.value;
    final generation = sales.billGeneration;
    final code = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text(
                  'Create Order'.tr,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              for (final type in types)
                ListTile(
                  key: ValueKey('start-${type['code']}'),
                  leading: Icon(saleTypeIcon(type['code'])),
                  title: Text(type['name']),
                  onTap: () =>
                      Navigator.pop(sheetContext, type['code'] as String),
                ),
            ],
          ),
        ),
      ),
    );
    if (code != null &&
        context.mounted &&
        sales.canOpenTable &&
        profile == sales.installation.value?.profileId &&
        identical(actor, sales.operator.value) &&
        generation == sales.billGeneration) {
      await _start(context, code);
    }
  }

  Future<void> _start(
    BuildContext context,
    String code, {
    String? company,
  }) async {
    final sales = controller.service;
    if (controller.openingTable.value || !sales.saleTypes.allows(code)) return;
    controller.openingTable.value = true;
    try {
      final profile = sales.installation.value?.profileId;
      final actor = sales.operator.value;
      final version = sales.billGeneration;
      if (code == 'delivery' && company == null) {
        company = await showDialog<String>(
          context: context,
          builder: (_) => SelectDeliveryCompanyDialogWidget(
            companies: sales.saleTypes.companies,
            selected: sales.saleTypes.defaultCompany,
          ),
        );
        if (company == null) return;
      }
      if (context.mounted &&
          profile == sales.installation.value?.profileId &&
          identical(actor, sales.operator.value) &&
          version == sales.billGeneration) {
        await sales.startCounterOrder(code, company: company);
      }
    } finally {
      controller.openingTable.value = false;
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final sales = controller.service;
    final choices = sales.saleTypes;
    final types = choices.counterTypes.toList();
    final delivery = choices.allows('delivery');
    final preferred = controller.orderDeskTab.value;
    final tab = preferred == OrderDeskTab.delivery && !delivery
        ? OrderDeskTab.pending
        : preferred;
    final enabled = sales.canOpenTable && !controller.openingTable.value;
    final colors = Theme.of(context).colorScheme;
    Widget createOrderButton(VoidCallback onPressed) =>
        FloatingActionButton.extended(
          heroTag: null,
          backgroundColor: colors.primary,
          foregroundColor: colors.onPrimary,
          onPressed: enabled ? onPressed : null,
          icon: const Icon(Icons.add),
          label: Text('Create Order'.tr),
        );

    return Stack(
      fit: StackFit.expand,
      children: [
        tab == OrderDeskTab.tables
            ? tables
            : PendingOrderInbox(
                key: ValueKey(sales.installation.value?.profileId),
                controller: controller,
                bottomInset: types.isNotEmpty ? 88 : 20,
                newDelivery: choices.allowsCounterSale('delivery')
                    ? (id) => _start(context, 'delivery', company: id)
                    : null,
                deliveryOnly: tab == OrderDeskTab.delivery,
              ),
        if (types.isNotEmpty && controller.showCreateOrderFab.value)
          PositionedDirectional(
            end: 16,
            bottom: 16,
            child: SafeArea(
              child: usesFullScreenDetail(context)
                  ? createOrderButton(() => _chooseOrderType(context, types))
                  : MenuAnchor(
                      key: ValueKey(sales.installation.value?.profileId),
                      menuChildren: [
                        for (final type in types)
                          MenuItemButton(
                            key: ValueKey('start-${type['code']}'),
                            leadingIcon: Icon(saleTypeIcon(type['code'])),
                            onPressed: enabled
                                ? () => _start(context, type['code'])
                                : null,
                            child: Text(type['name']),
                          ),
                      ],
                      builder: (_, menu, _) => createOrderButton(
                        () => menu.isOpen ? menu.close() : menu.open(),
                      ),
                    ),
            ),
          ),
      ],
    );
  });
}

class OrderDeskTabs extends StatelessWidget {
  const OrderDeskTabs({super.key, required this.controller});

  final SaleController controller;

  @override
  Widget build(BuildContext context) => Obx(() {
    final sales = controller.service;
    final delivery = sales.saleTypes.allows('delivery');
    final preferred = controller.orderDeskTab.value;
    final tab = preferred == OrderDeskTab.delivery && !delivery
        ? OrderDeskTab.pending
        : preferred;
    final data = OrderDeskData.of(context);
    final tableBillIds = {
      for (final bills in sales.pendingTableBills(sales.tables).values)
        for (final bill in bills) bill.id,
    };
    final tabs = [
      (
        OrderDeskTab.tables,
        Icons.table_restaurant_outlined,
        context.seatingText('tables'),
        tableBillIds.length,
      ),
      (
        OrderDeskTab.pending,
        Icons.receipt_long_outlined,
        'table_pending_bills'.tr,
        data.bills.length,
      ),
      if (delivery)
        (
          OrderDeskTab.delivery,
          Icons.delivery_dining,
          'order_delivery'.tr,
          data.deliveryCount,
        ),
    ];
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 520;
        return Center(
          child: Material(
            color: scheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: scheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Row(
                mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  for (final (value, icon, label, count) in tabs)
                    Flexible(
                      fit: compact ? FlexFit.tight : FlexFit.loose,
                      child: Builder(
                        builder: (context) {
                          final selected = tab == value;
                          final ink = selected
                              ? scheme.onPrimary
                              : scheme.onSurfaceVariant;
                          final badge = Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: ink.withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              value != OrderDeskTab.tables &&
                                      data.loading &&
                                      data.bills.isEmpty
                                  ? '…'
                                  : '$count',
                              style: TextStyle(
                                color: ink,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                          final name = Text(
                            label,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: ink,
                                  fontWeight: FontWeight.w600,
                                ),
                          );
                          return Semantics(
                            selected: selected,
                            button: true,
                            child: Material(
                              color: selected
                                  ? scheme.primary
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(7),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(7),
                                onTap: () =>
                                    controller.orderDeskTab.value = value,
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: compact ? 4 : 12,
                                    vertical: 8,
                                  ),
                                  child: compact
                                      ? Column(
                                          mainAxisSize: MainAxisSize.min,
                                          spacing: 3,
                                          children: [
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              spacing: 5,
                                              children: [
                                                Icon(
                                                  icon,
                                                  size: 16,
                                                  color: ink,
                                                ),
                                                badge,
                                              ],
                                            ),
                                            name,
                                          ],
                                        )
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          spacing: 7,
                                          children: [
                                            Icon(icon, size: 17, color: ink),
                                            Flexible(child: name),
                                            badge,
                                          ],
                                        ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  });
}
