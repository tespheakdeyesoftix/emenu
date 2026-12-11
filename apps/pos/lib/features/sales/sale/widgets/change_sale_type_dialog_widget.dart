import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/seating_labels.dart';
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
    required this.requiresTable,
    this.selected,
    this.tablesDisabled = false,
    this.bottomSheet = false,
  });
  final List<Json> types;
  final bool Function(String) requiresTable;
  final String? selected;
  final bool tablesDisabled;
  final bool bottomSheet;

  @override
  Widget build(BuildContext context) {
    final title = 'change_sale_type'.tr;
    final cancel = TextButton(
      onPressed: () => Navigator.pop(context),
      child: Text('cancel'.tr),
    );
    final choices = SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (types.isEmpty) Text('sale_type_unavailable'.tr),
          for (final type in types)
            Card(
              child: ListTile(
                leading: Icon(saleTypeIcon(type['code'])),
                title: Text(type['name']),
                subtitle: tablesDisabled && requiresTable(type['code'])
                    ? Text(context.seatingText('sale_type_requires_tables'))
                    : null,
                trailing: type['code'] == selected
                    ? const Icon(Icons.check)
                    : null,
                enabled: !tablesDisabled || !requiresTable(type['code']),
                onTap: () => Navigator.pop(context, type['code']),
              ),
            ),
        ],
      ),
    );
    if (!bottomSheet) {
      return AlertDialog(
        title: Text(title),
        content: SizedBox(width: 380, child: choices),
        actions: [cancel],
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .9,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              Flexible(child: choices),
              Align(alignment: AlignmentDirectional.centerEnd, child: cancel),
            ],
          ),
        ),
      ),
    );
  }
}
