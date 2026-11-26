import 'package:get/get.dart';

import '../../core/currency_format.dart';
import '../../core/pos_api.dart';
import '../../core/pricing.dart';
import '../../helpers/helper.dart' show catalogLabel;
import 'thermal_report_paper.dart';

List<TicketLine> saleProductsSummary(Json report, String baseCurrency) {
  if (report['product_rows'] is! List || report['sales'] is! List) {
    return [TicketLine('shift_unavailable'.tr)];
  }
  final products = jsonRows(report['product_rows']);
  final sales = jsonRows(report['sales']);
  final currencies = {
    for (final row in [...sales, ...products]) row['currency'] as String,
    if (sales.isEmpty && products.isEmpty) baseCurrency,
  }.toList()..sort();
  final lines = <TicketLine>[];
  for (final currency in currencies) {
    final groups = <String?, List<Json>>{};
    for (final row in products.where((row) => row['currency'] == currency)) {
      groups.putIfAbsent(row['category_id'] as String?, () => []).add(row);
    }
    String category(List<Json> group) =>
        (group.first['category_name'] ??
                group.first['category_id'] ??
                'report_uncategorized'.tr)
            .toString();
    final categories = groups.values.toList()
      ..sort((a, b) => category(a).compareTo(category(b)));
    if (currencies.length > 1) lines.add(TicketLine.title(currency));
    if (categories.isEmpty) {
      lines.add(
        TicketLine((sales.isEmpty ? 'no_sales' : 'shift_unavailable').tr),
      );
    } else {
      lines.add(TicketLine('report_product_amount_basis'.tr));
    }
    var units = 0;
    for (final group in categories) {
      lines.add(TicketLine.section(category(group)));
      var categoryAmount = 0;
      final items = [
        for (final row in group)
          (
            name: _productDescription(row),
            units: row['quantity_units'] as int,
            amount: row['subtotal_minor'] as int,
          ),
      ]..sort((a, b) => a.name.compareTo(b.name));
      for (final item in items) {
        units += item.units;
        categoryAmount += item.amount;
        lines.add(
          TicketLine(
            '${normalizedQuantity(item.units / 1000)} × ${item.name}',
            item.amount.toMinorCurrency(currency),
          ),
        );
      }
      lines.add(
        TicketLine(
          'report_category_total'.tr,
          categoryAmount.toMinorCurrency(currency),
          TicketStyle.total,
        ),
      );
    }
    final totals = sales.where((row) => row['currency'] == currency);
    int? sum(String key) => totals.any((row) => row[key] is! int)
        ? null
        : totals.fold<int>(0, (value, row) => value + (row[key] as int));
    String money(int? value) => value == null
        ? 'shift_unavailable'.tr
        : value.toMinorCurrency(currency);
    final subtotal = sum('subtotal_minor');
    final discount = sum('discount_minor');
    final tax = sum('tax_minor');
    final total = sum('amount_minor');
    final rounding =
        subtotal == null || discount == null || tax == null || total == null
        ? null
        : total - (subtotal - discount + tax);
    lines.addAll([
      TicketLine.section('bill_preview_summary'.tr),
      TicketLine(
        'cart_total_quantity'.tr,
        normalizedQuantity(units / 1000).toString(),
      ),
      TicketLine('cart_subtotal'.tr, money(subtotal)),
      TicketLine(
        'cart_discount'.tr,
        money(discount == null ? null : -discount),
      ),
      TicketLine('cart_tax_level'.tr, money(tax)),
      if (rounding != null && rounding != 0)
        TicketLine('split_rounding'.tr, money(rounding)),
      TicketLine("${'total'.tr} · $currency", money(total), TicketStyle.total),
    ]);
  }
  return lines;
}

String _productDescription(Json row) {
  final portion = row['portion_name'] ?? row['portion_id'];
  final name = [
    row['product_name'] ?? row['product_id'],
    if (portion != null && portion != '') portion,
  ].join(' · ');
  final modifiers = [
    for (final modifier in jsonRows(row['modifiers']))
      catalogLabel({
        ...modifier,
        'label':
            [
                  modifier['label'],
                  modifier['label_en'],
                  modifier['label_km'],
                  modifier['label_zh'],
                ]
                .whereType<String>()
                .where((label) => label.trim().isNotEmpty)
                .firstOrNull,
      }),
  ]..sort();
  return modifiers.isEmpty ? name : '$name\n${modifiers.join(', ')}';
}
