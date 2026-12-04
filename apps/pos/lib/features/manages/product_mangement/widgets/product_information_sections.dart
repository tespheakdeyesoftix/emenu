import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../../core/currency_format.dart';
import '../../../../core/pos_api.dart';
import '../product_detail_controller.dart';
import 'product_detail_section.dart';
import 'product_editor.dart';
import 'product_menu_picker.dart';
import 'product_printer_section.dart';
import 'product_settings_editors.dart';

class ProductOverviewSection extends StatelessWidget {
  const ProductOverviewSection(this.c, {super.key});
  final ProductDetailController c;
  @override
  Widget build(BuildContext context) {
    final p = c.product;
    final category = c
        .rows('categories')
        .where((r) => r['id'] == p['category_id'])
        .firstOrNull;
    return ProductDetailSection(
      'pd_overview',
      Icons.info_outline,
      open: true,
      children: [
        ProductFact(
          'sell_sort_category',
          category == null ? null : menuPath(category, c.rows('categories')),
        ),
        ProductFact(
          'manage_revenue_group',
          c
                  .rows('revenue_groups')
                  .where((r) => r['id'] == p['revenue_group'])
                  .firstOrNull?['name'] ??
              p['revenue_group'],
        ),
        ProductFact('pd_unit', p['unit']),
        ProductFact('pd_description', p['description']),
      ],
    );
  }
}

class ProductPriceSection extends StatelessWidget {
  const ProductPriceSection(this.c, {super.key});
  final ProductDetailController c;
  @override
  Widget build(BuildContext context) {
    final p = c.product, portions = jsonRows(p['portions']);
    return ProductDetailSection(
      'pd_prices',
      Icons.sell_outlined,
      children: [
        ProductFact(
          'manage_selling_price',
          (p['price_cents'] as num).toCurrency(c.currency),
        ),
        for (final row in c.rows('prices'))
          ProductFact(
            [
              row['name'],
              if (row['target_key'] != 'base')
                optionName(
                  portions
                          .where((r) => r['id'] == row['target_key'])
                          .firstOrNull ??
                      {'id': row['target_key']},
                ),
              if (productFlag(row['is_archived'])) 'pd_archived'.tr,
            ].join(' · '),
            (row['price_amount'] as num).toCurrency(c.currency),
          ),
      ],
    );
  }
}

class ProductConfigurationSections extends StatelessWidget {
  const ProductConfigurationSections(this.c, {super.key});
  final ProductDetailController c;
  @override
  Widget build(BuildContext context) {
    final p = c.product, menus = c.rows('menus');
    final selectedMenus = menus
        .where((r) => productFlag(r['selected']))
        .toList();
    final canChangeMenus =
        c.data.value?['menus_enabled'] == true &&
        c.data.value?['read_only'] != true;
    void showSaveError() {
      if (!context.mounted || c.isClosed || !c.service.allowed) return;
      final message = c.editError.value ?? c.loadError.value;
      if (message == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          action: c.stale.value
              ? SnackBarAction(label: 'refresh'.tr, onPressed: c.reload)
              : null,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProductDetailSection(
          'pd_pos',
          Icons.point_of_sale_outlined,
          children: [
            for (final flag in ProductDetailController.posOptions.entries)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(flag.value.tr),
                value: productFlag(p[flag.key]),
                onChanged: c.editable
                    ? (value) async {
                        await c.setPosOption(flag.key, value);
                        showSaveError();
                      }
                    : null,
              ),
          ],
        ),
        ProductPrinterSection(c, showSaveError: showSaveError),
        ProductDetailSection(
          'pd_menus',
          Icons.menu_book_outlined,
          count: selectedMenus.length,
          children: [
            for (final menu in selectedMenus)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(menuPath(menu, menus)),
                subtitle: menu['source'] == 'pos'
                    ? Text('pd_synced_menu'.tr)
                    : null,
                trailing: canChangeMenus
                    ? IconButton(
                        icon: const Icon(Icons.link_off_rounded),
                        tooltip: 'pd_unassign_menu'.trParams({
                          'menu': menuPath(menu, menus),
                        }),
                        onPressed: c.editable
                            ? () async {
                                await c.unassignMenu(menu['id'] as String);
                                showSaveError();
                              }
                            : null,
                      )
                    : null,
              ),
            if (selectedMenus.isEmpty) Text('pd_none_assigned'.tr),
            if (canChangeMenus)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  onPressed: c.editable
                      ? () => assignProductMenus(context, c)
                      : null,
                  icon: const Icon(Icons.menu_book_outlined),
                  label: Text('pd_assign_menu'.tr),
                ),
              ),
          ],
        ),
        ProductDetailSection(
          'pd_more',
          Icons.description_outlined,
          children: [
            for (final (key, label) in [
              ('name_km', 'pd_name_km'),
              ('name_en', 'pd_name_en'),
              ('name_zh', 'pd_name_zh'),
              ('rating', 'pd_rating'),
              ('calories', 'pd_calories'),
              ('prep_minutes', 'pd_prep'),
              ('sort_order', 'pd_sort_order'),
            ])
              ProductFact(label, p[key]),
            for (final (key, label) in [
              ('created_at', 'pd_created'),
              ('updated_at', 'pd_updated'),
              ('pos_source_updated_at', 'pd_source_updated'),
              ('pos_menu_updated_at', 'pd_menu_updated'),
            ])
              ProductFact(label, _timestamp(context, p[key] as String?)),
          ],
        ),
      ],
    );
  }

  String? _timestamp(BuildContext context, String? value) {
    if (value == null) return null;
    final raw = value.trim();
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    // SQLite CURRENT_TIMESTAMP stores UTC values without a timezone suffix.
    final instant = parsed.isUtc
        ? parsed
        : DateTime.tryParse('${raw}Z') ?? parsed;
    final snapshot = c.service.register.snapshot.value;
    final business = (snapshot?['context'] as Map?)?['business'] as Map?;
    final zone = tz.timeZoneDatabase.locations[business?['timezone']];
    final local = zone == null
        ? instant.toLocal()
        : tz.TZDateTime.from(instant, zone);
    final format = MaterialLocalizations.of(context);
    final time = format.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${format.formatShortDate(local)} · $time';
  }
}
