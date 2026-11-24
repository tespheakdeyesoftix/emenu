import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/pos_api.dart';

class ChangeTaxRuleDialogWidget extends StatelessWidget {
  const ChangeTaxRuleDialogWidget({
    super.key,
    required this.rules,
    required this.selectedId,
  });

  final List<Json> rules;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: Text('sale_change_tax_rule'.tr),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [for (final rule in rules) _choice(context, colors, rule)],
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

  Widget _choice(BuildContext context, ColorScheme colors, Json rule) {
    final taxes = <String>[];
    for (var i = 1; i <= 3; i++) {
      final rate = rule['tax_${i}_rate'] as num? ?? 0;
      if (rate <= 0) continue;
      final name = (rule['tax_${i}_name'] as String?)?.trim();
      final label = name == null || name.isEmpty
          ? '${'cart_tax_level'.tr} $i'
          : name;
      final percentage = rate == rate.roundToDouble()
          ? rate.toInt().toString()
          : rate.toString();
      taxes.add('$label: $percentage%');
    }
    final selected = selectedId == rule['id'];
    return ListTile(
      selected: selected,
      selectedTileColor: colors.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text(
        taxes.isEmpty
            ? 'sale_remove_tax'.tr
            : rule['tax_name'] as String? ?? '',
      ),
      subtitle: taxes.isEmpty ? null : Text(taxes.join('\n')),
      trailing: selected ? const Icon(Icons.check_rounded) : null,
      onTap: () => Navigator.pop(context, rule['id'] as String),
    );
  }
}
