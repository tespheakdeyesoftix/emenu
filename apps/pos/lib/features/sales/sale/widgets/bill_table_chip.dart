import 'package:flutter/material.dart';
import 'package:get/get.dart';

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
    tooltip: 'table_plan'.tr,
    onTap: onTap,
    onRemove: onRemove,
    removeTooltip: 'remove_table'.tr,
  );
}
