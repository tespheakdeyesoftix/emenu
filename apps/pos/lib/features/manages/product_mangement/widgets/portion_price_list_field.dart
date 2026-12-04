import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';
import '../../../../shared/forms/app_selection_field.dart';
import '../product_detail_controller.dart';

class PortionPriceListField extends StatelessWidget {
  const PortionPriceListField(this.controller, this.draft, {super.key});

  final ProductDetailController controller;
  final Json draft;

  @override
  Widget build(BuildContext context) => Obx(() {
    final options = controller.priceLists.value;
    final loading = controller.loadingPriceLists.value;
    final error = controller.priceListError.value;
    final selected = draft['priceRule'] as String? ?? '';
    final names = <String, String>{
      for (final row in options ?? const <Json>[])
        if (row['id'] case final String id when id.isNotEmpty)
          id: row['name'] as String? ?? id,
    };
    // Existing portions can have a free-text rule or an archived price list.
    if (selected.isNotEmpty) names.putIfAbsent(selected, () => selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        AppSelectionField<String>(
          label: 'pd_price_list',
          isExpanded: true,
          initialValue: selected,
          items: [
            DropdownMenuItem(value: '', child: Text('pd_no_price_list'.tr)),
            for (final entry in names.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(entry.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: options != null &&
                  error == null &&
                  !loading &&
                  controller.editable
              ? (value) => draft['priceRule'] = value ?? ''
              : null,
        ),
        if (loading)
          const LinearProgressIndicator()
        else if (error != null)
          Row(
            spacing: 8,
            children: [
              Expanded(child: Text(error)),
              TextButton(
                onPressed: controller.editable ? controller.loadPriceLists : null,
                child: Text('retry'.tr),
              ),
            ],
          ),
      ],
    );
  });
}
