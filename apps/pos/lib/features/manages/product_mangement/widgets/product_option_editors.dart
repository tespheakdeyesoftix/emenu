import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/pos_api.dart';
import '../product_detail_controller.dart';
import 'portion_price_list_field.dart';
import 'product_editor.dart';

Json _newOption() => {
  'id': const Uuid().v4(),
  'labelKm': '',
  'labelEn': '',
  'labelZh': '',
  'priceCents': null,
  'prefix': '',
};
List<Widget> _labels(Json row) => [
  editText(row, 'labelKm', 'pd_name_km', required: true),
  ExpansionTile(
    key: ValueKey('languages-${row['id']}'),
    tilePadding: EdgeInsets.zero,
    title: Text('pd_translations'.tr),
    children: [
      editText(row, 'labelEn', 'pd_name_en'),
      const SizedBox(height: 12),
      editText(row, 'labelZh', 'pd_name_zh'),
    ],
  ),
];

Future<void> editProductOption(
  BuildContext context,
  ProductDetailController c, {
  required bool portion,
  Json? item,
}) {
  final key = portion ? 'portions' : 'modifierGroups';
  final items = jsonRows(c.product[key]);
  final draft =
      item ??
      (portion
          ? {'id': const Uuid().v4(), 'priceCents': c.product['price_cents']}
          : {
              'id': const Uuid().v4(),
              'required': false,
              'multiple': false,
              'options': [_newOption()],
            });
  final branches = c.rows('branches');
  if (portion && c.editable) unawaited(c.loadPriceLists());
  return editProductSection(
    context,
    c,
    title: portion ? 'pd_portion' : 'pd_group',
    section: portion ? 'portions' : 'modifiers',
    initial: draft,
    submit: (edited) => {
      key: [
        for (final row in items)
          if (row['id'] == edited['id']) edited else row,
        if (item == null) edited,
      ],
    },
    fields: (ctx, d, rebuild) => [
      ..._labels(d),
      if (portion) ...[
        editText(
          d,
          'priceCents',
          'manage_selling_price',
          numeric: true,
          currency: c.currency,
        ),
        editText(d, 'unit', 'pd_unit'),
        DropdownButtonFormField<String>(
          initialValue: d['branchId'] ?? '',
          isExpanded: true,
          decoration: InputDecoration(labelText: 'pd_branch'.tr),
          items: [
            DropdownMenuItem(value: '', child: Text('pd_all_branches'.tr)),
            for (final b in branches)
              DropdownMenuItem(
                value: b['id'] as String,
                child: Text(b['name']),
              ),
          ],
          onChanged: (v) => d['branchId'] = v == '' ? null : v,
        ),
        PortionPriceListField(c, d),
      ] else ...[
        editSwitch(d, 'required', 'pd_selection_required', rebuild),
        editSwitch(d, 'multiple', 'pd_multiple_options', rebuild),
        for (final option in (d['options'] as List).cast<Json>())
          Card(
            key: ValueKey(option['id']),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'pd_choice'.tr,
                          style: Theme.of(ctx).textTheme.titleSmall,
                        ),
                      ),
                      IconButton(
                        tooltip: 'pd_remove_choice'.tr,
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: (d['options'] as List).length > 1
                            ? () {
                                (d['options'] as List).remove(option);
                                rebuild();
                              }
                            : null,
                      ),
                    ],
                  ),
                  ..._labels(option),
                  editText(
                    option,
                    'priceCents',
                    'pd_price_adjustment',
                    numeric: true,
                    optional: true,
                    signed: true,
                    currency: c.currency,
                  ),
                  editText(option, 'prefix', 'pd_prefix'),
                ],
              ),
            ),
          ),
        OutlinedButton.icon(
          onPressed: (d['options'] as List).length < 30
              ? () {
                  (d['options'] as List).add(_newOption());
                  rebuild();
                }
              : null,
          icon: const Icon(Icons.add),
          label: Text('pd_add_choice'.tr),
        ),
      ],
    ],
  );
}

Future<void> removeProductOption(
  BuildContext context,
  ProductDetailController c, {
  required bool portion,
  required Json item,
}) {
  final key = portion ? 'portions' : 'modifierGroups';
  return editProductSection(
    context,
    c,
    title: portion ? 'pd_remove_portion' : 'pd_remove_group',
    section: portion ? 'portions' : 'modifiers',
    initial: {
      key: jsonRows(c.product[key])
          .where((r) => r['id'] != item['id'])
          .toList(),
    },
    fields: (_, d, rebuild) => [
      Text(optionName(item)),
      Text((portion ? 'pd_remove_portion_hint' : 'pd_remove_group_hint').tr),
    ],
  );
}
