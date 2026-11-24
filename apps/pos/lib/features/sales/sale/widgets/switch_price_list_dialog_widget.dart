import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';

class SwitchPriceListDialogWidget extends StatelessWidget {
  const SwitchPriceListDialogWidget({
    super.key,
    required this.rules,
    required this.selectedId,
    this.defaultName,
  });

  final List<Json> rules;
  final String? selectedId, defaultName;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    Widget choice(String? id, String label, {String? subtitle}) {
      final selected = id == selectedId;
      return ListTile(
        selected: selected,
        selectedTileColor: colors.primaryContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(label),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: selected ? const Icon(Icons.check_rounded) : null,
        onTap: () => Navigator.pop(context, id ?? ''),
      );
    }

    return AlertDialog(
      scrollable: true,
      title: Text('sale_change_price_list_rule'.tr),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            choice(null, 'sale_profile_price_default'.tr, subtitle: defaultName),
            for (final rule in rules)
              choice(rule['id'] as String, rule['name'] as String),
          ],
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
}
