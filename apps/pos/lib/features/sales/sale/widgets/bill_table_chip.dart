import 'package:flutter/material.dart';

import '../../../../shared/seating_labels.dart';
import 'bill_info_chip.dart';

class BillTableChip extends StatelessWidget {
  const BillTableChip({
    super.key,
    required this.label,
    required this.onTap,
    this.onRemove,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => BillInfoChip(
    icon: Icons.table_restaurant_outlined,
    label: label,
    tooltip: context.seatingText('table_plan'),
    onTap: onTap,
    onRemove: onRemove,
    removeTooltip: context.seatingText('remove_table'),
  );
}
