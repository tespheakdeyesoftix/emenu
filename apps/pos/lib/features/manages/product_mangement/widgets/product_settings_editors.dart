import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../shared/forms/category_picker_field.dart';
import '../../../../helpers/helper.dart';
import '../product_detail_controller.dart';
import 'product_editor.dart';
import 'product_name_languages_button.dart';

Future<void> editBasics(BuildContext context, ProductDetailController c) {
  final p = c.product;
  var showOtherNames = false;
  final initial = <String, dynamic>{
    for (final key in [
      'name_km',
      'name_en',
      'name_zh',
      'code',
      'description',
      'unit',
      'category_id',
      'revenue_group',
    ])
      key: p[key] ?? '',
    'name_km': p['name_km'] ?? p['name'],
    'price': p['price_cents'],
    'is_available': productFlag(p['is_available']),
    'is_featured': productFlag(p['is_featured']),
  };
  return editProductSection(
    context,
    c,
    title: 'pd_edit_product',
    section: 'basic',
    initial: initial,
    submit: (v) => {
      ...v,
      'price_minor': ((v['price'] as num) * (c.currency == 'USD' ? 100 : 1))
          .round(),
    }..remove('price'),
    fields: (ctx, d, rebuild) => [
      editText(
        d,
        'name_km',
        'pd_name_km',
        required: true,
        suffixIcon: ProductNameLanguagesButton(
          expanded: showOtherNames,
          onPressed: c.editable
              ? () {
                  showOtherNames = !showOtherNames;
                  rebuild();
                }
              : null,
        ),
      ),
      if (showOtherNames) ...[
        editText(d, 'name_en', 'pd_name_en'),
        editText(d, 'name_zh', 'pd_name_zh'),
      ],
      editText(d, 'code', 'manage_sort_code', maxLength: 64),
      CategoryPickerField(
        categories: c
            .rows('categories')
            .where(
              (r) => productFlag(r['is_active']) || r['id'] == p['category_id'],
            )
            .toList(),
        value: d['category_id'],
        onChanged: (id) {
          d['category_id'] = id;
          rebuild();
        },
      ),
      DropdownButtonFormField<String>(
        decoration: InputDecoration(labelText: 'manage_revenue_group'.tr),
        isExpanded: true,
        initialValue: d['revenue_group'],
        items: [
          for (final g in c.rows('revenue_groups'))
            if (g['enabled'] == true || g['id'] == p['revenue_group'])
              DropdownMenuItem(
                value: g['id'] as String,
                child: Text(g['name']),
              ),
        ],
        onChanged: (v) => d['revenue_group'] = v,
      ),
      if (jsonRows(p['portions']).isEmpty)
        editText(
          d,
          'price',
          'manage_selling_price',
          numeric: true,
          currency: c.currency,
        ),
      editText(d, 'unit', 'pd_unit'),
      editText(d, 'description', 'pd_description', lines: 3),
      editSwitch(d, 'is_available', 'pd_chip_published', rebuild),
      editSwitch(d, 'is_featured', 'pd_chip_favorite', rebuild),
    ],
  );
}

String menuPath(Json menu, List<Json> menus) {
  final parts = <String>[], seen = <String>{};
  Json? node = menu;
  while (node != null && seen.add(node['id'])) {
    parts.add(catalogLabel(node));
    final parent = node['parent_id'];
    node = menus.where((r) => r['id'] == parent).firstOrNull;
  }
  return parts.reversed.join(' › ');
}
