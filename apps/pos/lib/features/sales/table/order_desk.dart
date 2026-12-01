import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/sale_types.dart';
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
    final types = sales.saleTypes.types
        .where((t) => allowsTablelessSale(t['code']))
        .toList();
    final delivery = types.any((t) => t['code'] == 'delivery');
    final preferred = controller.orderDeskTab.value;
    final tab = preferred == OrderDeskTab.delivery && !delivery
        ? OrderDeskTab.pending
        : preferred;
    final enabled = sales.canOpenTable && !controller.openingTable.value;
    return Stack(
      fit: StackFit.expand,
      children: [
        tab == OrderDeskTab.tables
            ? tables
            : PendingOrderInbox(
                key: ValueKey(sales.installation.value?.profileId),
                controller: controller,
                bottomInset: types.isNotEmpty ? 88 : 20,
                newDelivery: (id) => _start(context, 'delivery', company: id),
                deliveryOnly: tab == OrderDeskTab.delivery,
              ),
        if (types.isNotEmpty)
          PositionedDirectional(
            end: 16,
            bottom: 16,
            child: SafeArea(
              child: MenuAnchor(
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
                builder: (context, menu, _) => FloatingActionButton.extended(
                  heroTag: null,
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                  onPressed: enabled
                      ? () => menu.isOpen ? menu.close() : menu.open()
                      : null,
                  icon: const Icon(Icons.add),
                  label: Text('Create Order'.tr),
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
    final delivery = controller.service.saleTypes.allows('delivery');
    final preferred = controller.orderDeskTab.value;
    final tab = preferred == OrderDeskTab.delivery && !delivery
        ? OrderDeskTab.pending
        : preferred;
    final data = OrderDeskData.of(context);
    final tabs = [
      (
        OrderDeskTab.tables,
        Icons.table_restaurant_outlined,
        'tables'.tr,
        data.bills.where((bill) => bill.data['sale_type'] == 'dine_in').length,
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
                              data.loading && data.bills.isEmpty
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
