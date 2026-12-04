import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../core/currency_format.dart';
import '../product_detail_controller.dart';
import 'product_detail_section.dart';
import 'product_editor.dart';
import 'product_option_editors.dart';

class ProductOptionSection extends StatelessWidget {
  const ProductOptionSection(this.c, {required this.portion, super.key});
  final ProductDetailController c;
  final bool portion;
  @override
  Widget build(BuildContext context) {
    final rows = jsonRows(c.product[portion ? 'portions' : 'modifierGroups']);
    return ProductDetailSection(
      portion ? 'pd_portions' : 'pd_modifiers',
      portion ? Icons.restaurant_outlined : Icons.tune_rounded,
      count: rows.length,
      action: c.editable
          ? TextButton.icon(
              onPressed: rows.length < (portion ? 20 : 12)
                  ? () => editProductOption(context, c, portion: portion)
                  : null,
              icon: const Icon(Icons.add),
              label: Text((portion ? 'pd_add_portion' : 'pd_add_group').tr),
            )
          : null,
      children: [
        for (final item in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        optionName(item),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (c.editable) ...[
                      IconButton(
                        tooltip: 'pd_edit'.tr,
                        onPressed: () => editProductOption(
                          context,
                          c,
                          portion: portion,
                          item: item,
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 19),
                      ),
                      IconButton(
                        tooltip: 'pd_remove'.tr,
                        onPressed: () => removeProductOption(
                          context,
                          c,
                          portion: portion,
                          item: item,
                        ),
                        icon: const Icon(Icons.delete_outline, size: 19),
                      ),
                    ],
                  ],
                ),
                for (final (k, label) in [
                  ('labelKm', 'pd_name_km'),
                  ('labelEn', 'pd_name_en'),
                  ('labelZh', 'pd_name_zh'),
                ])
                  if (item[k] != optionName(item)) ProductFact(label, item[k]),
                if (portion) ...[
                  ProductFact(
                    'manage_selling_price',
                    (item['priceCents'] as num?)?.toCurrency(c.currency),
                  ),
                  ProductFact('pd_unit', item['unit']),
                  ProductFact(
                    'pd_branch',
                    c
                            .rows('branches')
                            .where((b) => b['id'] == item['branchId'])
                            .firstOrNull?['name'] ??
                        'pd_all_branches'.tr,
                  ),
                  if (item['priceRule'] case final String id when id.isNotEmpty)
                    Obx(() => ProductFact('pd_price_list', c.priceListName(id))),
                ] else ...[
                  Text(
                    [
                      (productFlag(item['required'])
                              ? 'pd_required_selection'
                              : 'pd_optional_selection')
                          .tr,
                      (productFlag(item['multiple']) ? 'pd_multi' : 'pd_single')
                          .tr,
                    ].join(' · '),
                  ),
                  for (final opt in jsonRows(item['options']))
                    ProductFact(
                      [opt['prefix'], optionName(opt)]
                          .whereType<String>()
                          .where((v) => v.isNotEmpty)
                          .join(' '),
                      [
                        if (opt['priceCents'] is num)
                          (opt['priceCents'] as num).toCurrency(c.currency),
                        for (final key in ['labelKm', 'labelEn', 'labelZh'])
                          if ((opt[key] ?? '') != '' &&
                              opt[key] != optionName(opt))
                            opt[key],
                        if (opt['priceCents'] == null) 'pd_no_adjustment'.tr,
                      ].join(' · '),
                    ),
                ],
                const Divider(),
              ],
            ),
          ),
      ],
    );
  }
}
