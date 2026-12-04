import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';

IconData saleTypeIcon(String? code) => switch (code) {
  'dine_in' => Icons.restaurant_outlined,
  'take_away' => Icons.takeout_dining_outlined,
  'delivery' => Icons.delivery_dining,
  'pickup' => Icons.shopping_bag_outlined,
  _ => Icons.sell_outlined,
};

class ChangeSaleTypeDialogWidget extends StatelessWidget {
  const ChangeSaleTypeDialogWidget({
    super.key,
    required this.types,
    this.selected,
    this.tablesDisabled = false,
    this.unavailableDineIn,
  });
  final List<Json> types;
  final String? selected;
  final bool tablesDisabled;
  final ({String name, String reason})? unavailableDineIn;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('change_sale_type'.tr),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            if (types.isEmpty) Text('sale_type_unavailable'.tr),
            if (unavailableDineIn case final unavailable?)
              Card(
                child: ListTile(
                  enabled: false,
                  leading: Icon(saleTypeIcon('dine_in')),
                  title: Text(unavailable.name),
                  subtitle: Text(unavailable.reason),
                ),
              ),
            for (final type in types)
              Card(
                child: ListTile(
                  leading: Icon(saleTypeIcon(type['code'])),
                  title: Text(type['name']),
                  subtitle:
                      type['code'] == 'dine_in' &&
                          tablesDisabled &&
                          selected != 'dine_in'
                      ? Text('dine_in_requires_tables'.tr)
                      : null,
                  trailing: type['code'] == selected
                      ? const Icon(Icons.check)
                      : null,
                  enabled:
                      type['code'] != 'dine_in' ||
                      !tablesDisabled ||
                      selected == 'dine_in',
                  onTap: () => Navigator.pop(context, type['code']),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
    ],
  );
}
