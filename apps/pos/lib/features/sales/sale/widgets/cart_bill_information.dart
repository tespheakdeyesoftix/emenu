import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/seating_labels.dart';
import '../../../../core/bill_information.dart';
import '../../../../helpers/helper.dart';
import '../../sale_controller.dart';
import '../sale_service.dart';
import 'bill_info_chip.dart';
import 'bill_info_scroll_row.dart';
import 'bill_table_chip.dart';
import 'change_sale_type_dialog_widget.dart';
import 'select_table_number_widget.dart';

class CartBillInformation extends GetView<SaleController> {
  const CartBillInformation({super.key});

  Widget _saleTypeChip(BuildContext context) {
    final service = controller.service;
    final choices = service.saleTypes;
    final type = service.saleType;
    final company = service.deliveryCompany;
    final label = [
      type == null ? 'sale_type'.tr : choices.typeName(type),
      if (company != null) choices.companyName(company),
    ].join(' · ');
    BillInfoChip chip(VoidCallback? onTap) => BillInfoChip(
      key: const ValueKey('bill-sale-type'),
      icon: saleTypeIcon(type),
      label: label,
      tooltip: (type == 'delivery' ? 'sale_type' : 'change_sale_type').tr,
      onTap: onTap,
    );

    if (!service.cartEditable) return chip(null);
    if (type != 'delivery' || !choices.allows('delivery')) {
      return chip(() => controller.changeSaleType(context));
    }
    return MenuAnchor(
      builder: (_, menu, _) => chip(menu.isOpen ? menu.close : () => menu.open()),
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.sell_outlined),
          onPressed: () => controller.changeSaleType(context),
          child: Text('change_sale_type'.tr),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.delivery_dining),
          onPressed: () => controller.changeDeliveryCompany(context),
          child: Text('change_delivery_company'.tr),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final service = controller.service;
    final tableMode = service.tableMode;
    final table = service.selectedTable;
    final localizations = MaterialLocalizations.of(context);
    String dateLabel(DateTime? date, {bool compact = true}) {
      if (date == null) return 'bill_not_open'.tr;
      return compact
          ? localizations.formatShortMonthDay(date)
          : localizations.formatFullDate(date);
    }

    final day = service.context['working_day'] as Map?;
    final shift = service.context['cashier_shift'] as Map?;
    final workingDate = parseBillDate(day?['business_date']);
    final shiftLabel = shift == null
        ? 'bill_not_open'.tr
        : shift['opened_by_name'] as String? ?? 'bill_active'.tr;
    final postingDate = parseBillDate(service.postingDate);
    final postingDateTooltip =
        '${'posting_date'.tr} · ${dateLabel(postingDate, compact: false)}';
    final dateEditable =
        !service.requiresCashierShift && service.supportsBillInformation;
    final guestEditable =
        service.cartEditable &&
        ((tableMode != 'disabled' && service.tableId.value != null) ||
            service.supportsBillInformation);
    return BillInfoScrollRow(
      key: const ValueKey('cart-bill-information'),
      children: [
        for (final number in service.cart
            .where((line) => !line.submitted && line.order['online_order'] != null)
            .map((line) => '${line.order['online_order']['number'] ?? line.order['online_order']['id']}').toSet())
          BillInfoChip(
            icon: Icons.shopping_bag_outlined,
            label: '#$number',
            tooltip: 'online_submit_first'.tr,
          ),
        if (service.saleTypes.supported) _saleTypeChip(context),
        if (tableMode != 'disabled')
          BillTableChip(
            key: const ValueKey('bill-table'),
            label: table == null
                ? (service.missingRequiredTable
                      ? context.seatingText('table_plan_select_table')
                      : tableMode == 'optional'
                      ? 'counter'.tr
                      : context.seatingText('table'))
                : tableLabel(table),
            onRemove: service.canRemoveTable ? service.removeTable : null,
            onTap: service.missingRequiredTable && service.cartEditable
                ? () => controller.assignRequiredSaleTable(context)
                : service.supportsTableChanges
                ? () => controller.changeMergeTable(context)
                : () => SelectTableNumberWidget.open(context),
          ),
        if (service.promptGuestCover)
          BillInfoChip(
            key: const ValueKey('bill-guests'),
            icon: Icons.groups_outlined,
            label: service.guestCover.value?.toString() ?? '—',
            tooltip: 'guest_cover'.tr,
            onTap: guestEditable
                ? () => controller.editBillGuestCover(context)
                : null,
          ),
        if (service.usesWorkingDay)
          BillInfoChip(
            key: const ValueKey('bill-working-day'),
            icon: Icons.calendar_month_outlined,
            label: dateLabel(workingDate),
            tooltip:
                '${'working_day'.tr} · ${dateLabel(workingDate, compact: false)}',
          ),
        if (service.requiresCashierShift)
          BillInfoChip(
            key: const ValueKey('bill-cashier-shift'),
            icon: Icons.badge_outlined,
            label: shiftLabel,
            tooltip: '${'cashier_shift'.tr} · $shiftLabel',
          ),
        if (!service.usesWorkingDay || workingDate == null)
          BillInfoChip(
            key: const ValueKey('bill-posting-date'),
            icon: Icons.event_outlined,
            label: dateLabel(postingDate),
            trailing: dateEditable ? Icons.edit_outlined : Icons.lock_outline,
            tooltip: service.requiresCashierShift
                ? '$postingDateTooltip\n${'POSTING_DATE_LOCKED'.tr}'
                : !service.supportsBillInformation
                ? '$postingDateTooltip\n${'SERVER_UPGRADE_REQUIRED'.tr}'
                : postingDateTooltip,
            onTap: service.canEditPostingDate
                ? () => controller.editPostingDate(context)
                : null,
          ),
      ],
    );
  });
}
