import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/currency_format.dart';
import '../../../../core/bill_information.dart';
import '../../../../core/pos_api.dart';
import '../../../../core/pricing.dart';
import '../../../../helpers/helper.dart';
import '../../../../shared/detail_dialog.dart';
import '../cart_line.dart';
import '../sale_history_entry.dart' show displaySaleReference;
import '../sale_service.dart';
import 'cart_summary.dart';

class ViewTempBillDialogWidget extends StatelessWidget {
  const ViewTempBillDialogWidget({super.key, required this.service});

  final SaleService service;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final heading = theme.textTheme.titleSmall;
    final lines = service.cart.toList();
    final lineAmounts = lines.map(service.previewTotalOf).toList();
    final config = service.quoteConfig;
    final summary = CartLine.billTotals(
      lines,
      config,
      service.billDiscount,
      previews: lineAmounts,
    );
    final currency = service.currency;
    final note = service.saleNote.value?.trim();

    return DetailDialog(
      title: 'sale_view_bill'.tr,
      child: SizedBox(
        width: 880,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!usesFullScreenDetail(context)) Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'sale_view_bill'.tr,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'close'.tr,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ColoredBox(
                color: colors.surfaceContainerHigh,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 18,
                        children: [
                          _BillInformation(service: service),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 8,
                            children: [
                              Text('sales_items'.tr, style: heading),
                              _BillItems(
                                items: _groupBillItems(lines, lineAmounts),
                                currency: currency,
                              ),
                            ],
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: SizedBox(
                              width: 390,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'bill_preview_summary'.tr,
                                    style: heading,
                                  ),
                                  CartSummary(
                                    amounts: summary.totals,
                                    billDiscount: service.billDiscount,
                                    billDiscountAmount: summary.billDiscount,
                                    taxRule: defaultTaxRule(config),
                                    currency: currency,
                                    needsDiscountReview:
                                        service.needsDiscountReview,
                                    subtotalLabel: summary.totals.tax != 0
                                        ? 'bill_preview_subtotal_before_tax'.tr
                                        : null,
                                  ),
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: colors.surfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: CartAmount(
                                        label: 'total'.tr,
                                        amount: summary.totals.total
                                            .toMinorCurrency(currency),
                                        prominent: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const Divider(height: 1),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 4,
                            children: [
                              Text('sale_note'.tr, style: heading),
                              Text(note == null || note.isEmpty ? '—' : note),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BillInformation extends StatelessWidget {
  const _BillInformation({required this.service});

  final SaleService service;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = jsonObject(service.context['profile']);
    final customer = service.selectedCustomer;
    final table = service.selectedTable;
    final postingDate = parseBillDate(service.postingDate);
    final status = switch (service.activeSaleStatus) {
      'occupied' => 'sales_submitted',
      'bill_requested' => 'table_bill_requested',
      'hold' => 'table_hold',
      _ => 'cart_new_line',
    };
    final issuer = _BillInfoGroup(
      title: service.business['name'] as String? ?? 'ePOS',
      titleStyle: theme.textTheme.titleLarge,
      fields: [
        if (profile['name'] case final String register)
          ('shift_register', register),
        if (service.operator.value case final operator?)
          ('bill_preview_cashier', operator.displayName),
      ],
    );
    final recipient = _BillInfoGroup(
      title: 'bill_preview_bill_to'.tr,
      name: customer == null ? 'default_customer'.tr : catalogLabel(customer),
      fields: [
        if (table != null) ('table', tableLabel(table)),
        if (service.guestCover.value case final guests?)
          ('guest_cover', guests.toString()),
      ],
    );
    final details = _BillInfoGroup(
      title: 'bill_preview_bill_details'.tr,
      fields: [
        if (service.activeBillId case final id?)
          (
            'sales_reference',
            displaySaleReference(id, service.activeDocumentNumber),
          ),
        if (postingDate != null)
          (
            'posting_date',
            MaterialLocalizations.of(context).formatShortDate(postingDate),
          ),
        ('sales_status', status.tr),
      ],
    );

    return Container(
      padding: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, bounds) {
          if (bounds.maxWidth >= 660) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 24,
              children: [
                Expanded(flex: 5, child: issuer),
                Expanded(flex: 4, child: recipient),
                Expanded(flex: 5, child: details),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              issuer,
              if (bounds.maxWidth >= 420)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    Expanded(child: recipient),
                    Expanded(child: details),
                  ],
                )
              else ...[
                recipient,
                details,
              ],
            ],
          );
        },
      ),
    );
  }
}

class _BillInfoGroup extends StatelessWidget {
  const _BillInfoGroup({
    required this.title,
    required this.fields,
    this.titleStyle,
    this.name,
  });

  final String title;
  final TextStyle? titleStyle;
  final String? name;
  final List<(String, String)> fields;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Text(
          title,
          style:
              titleStyle ?? theme.textTheme.labelMedium?.copyWith(color: muted),
        ),
        if (name case final customerName?)
          Text(customerName, style: theme.textTheme.titleSmall),
        for (final (label, value) in fields)
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '${label.tr}  ',
                  style: TextStyle(color: muted),
                ),
                TextSpan(
                  text: value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}

typedef _BillItemKey = ({
  Object? productId,
  String? openProductName,
  String? unit,
  int price,
  Object? portionId,
  String modifiers,
  int fixedDiscount,
  int? discountBps,
});

List<_BillItem> _groupBillItems(
  List<CartLine> lines,
  List<BillTotals> amounts,
) {
  final groups = <_BillItemKey, _BillItem>{};
  for (final (index, line) in lines.indexed) {
    final modifierIds =
        line.modifiers.map((modifier) => modifier['id'].toString()).toList()
          ..sort();
    final key = (
      productId: line.product['id'],
      openProductName: line.openProductName,
      unit: line.product['unit']?.toString().trim(),
      price: line.unit,
      portionId: line.portion?['id'],
      modifiers: jsonEncode(modifierIds),
      fixedDiscount: line.discountBps == null ? line.discount : 0,
      discountBps: line.discountBps,
    );
    groups.putIfAbsent(key, () => _BillItem(line)).add(line, amounts[index]);
  }
  return groups.values.toList(growable: false);
}

class _BillItem {
  _BillItem(this.line);

  final CartLine line;
  final noteQuantities = <String, int>{};
  int quantityThousandths = 0;
  int freeQuantityThousandths = 0;
  int discount = 0;
  int amount = 0;

  void add(CartLine line, BillTotals totals) {
    final units = (line.quantity * 1000).round();
    quantityThousandths += units;
    if (line.isFree) freeQuantityThousandths += units;
    final note = line.note?.trim();
    if (note != null && note.isNotEmpty) {
      noteQuantities[note] = (noteQuantities[note] ?? 0) + units;
    }
    // Sum the original rounded line amounts and discounts for the preview.
    discount += totals.discount;
    amount += totals.gross - totals.discount;
  }
}

String _displayQuantity(int thousandths) =>
    normalizedQuantity(thousandths / 1000).toString();

class _BillItems extends StatefulWidget {
  const _BillItems({required this.items, required this.currency});

  final List<_BillItem> items;
  final String currency;

  @override
  State<_BillItems> createState() => _BillItemsState();
}

class _BillItemsState extends State<_BillItems> {
  final _horizontalScroll = ScrollController();

  @override
  void dispose() {
    _horizontalScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final header = theme.textTheme.labelLarge;
    final table = Table(
      border: TableBorder(
        horizontalInside: BorderSide(color: colors.outlineVariant),
      ),
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      columnWidths: const {
        0: FixedColumnWidth(48),
        1: FlexColumnWidth(3),
        2: FlexColumnWidth(1),
        3: FlexColumnWidth(1),
        4: FlexColumnWidth(1.3),
        5: FlexColumnWidth(1.1),
      },
      children: [
        TableRow(
          decoration: BoxDecoration(color: colors.surfaceContainerHigh),
          children: [
            _cell('bill_preview_number'.tr, style: header),
            _cell('bill_preview_description'.tr, style: header),
            _cell('bill_preview_quantity'.tr, style: header, numeric: true),
            _cell('cart_price'.tr, style: header, numeric: true),
            _cell('cart_discount'.tr, style: header, numeric: true),
            _cell('amount'.tr, style: header, numeric: true),
          ],
        ),
        for (final (index, item) in widget.items.indexed)
          TableRow(
            children: [
              _cell('${index + 1}'),
              _description(context, item),
              _cell(_displayQuantity(item.quantityThousandths), numeric: true),
              _cell(
                item.line.unit.toMinorCurrency(widget.currency),
                numeric: true,
              ),
              _cell(
                item.discount == 0 && item.line.discountBps == null
                    ? '—'
                    : displayDiscount(
                        -item.discount,
                        widget.currency,
                        rateBps: item.line.discountBps,
                      ),
                numeric: true,
              ),
              _cell(
                item.amount.toMinorCurrency(widget.currency),
                style: theme.textTheme.titleSmall,
                numeric: true,
              ),
            ],
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, bounds) {
            const minWidth = 620.0;
            if (bounds.maxWidth >= minWidth) return table;
            return Scrollbar(
              controller: _horizontalScroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _horizontalScroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 10),
                child: SizedBox(width: minWidth, child: table),
              ),
            );
          },
        ),
        if (widget.items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'cart_empty'.tr,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  Widget _cell(String text, {TextStyle? style, bool numeric = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
        child: Text(
          text,
          textAlign: numeric ? TextAlign.end : TextAlign.start,
          style: style,
        ),
      );

  Widget _description(BuildContext context, _BillItem item) {
    final theme = Theme.of(context);
    final line = item.line;
    final name = line.name(Get.locale?.languageCode ?? 'km');
    final code = line.product['code']?.toString().trim();
    final unit = line.portion == null
        ? line.product['unit']?.toString().trim()
        : catalogLabel(line.portion!);
    final details = [
      if (unit != null && unit.isNotEmpty) unit,
      for (final modifier in line.modifiers) catalogLabel(modifier),
      if (item.freeQuantityThousandths == item.quantityThousandths)
        'cart_free'.tr
      else if (item.freeQuantityThousandths > 0)
        '${'cart_free'.tr} × ${_displayQuantity(item.freeQuantityThousandths)}',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3,
        children: [
          Text(
            code == null || code.isEmpty || code == name
                ? name
                : '$code · $name',
            style: theme.textTheme.titleSmall,
          ),
          if (details.isNotEmpty)
            Text(
              details.join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          for (final entry in item.noteQuantities.entries)
            Text(
              entry.value == item.quantityThousandths
                  ? entry.key
                  : '${_displayQuantity(entry.value)} × ${entry.key}',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
