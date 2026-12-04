import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ProductNameLanguagesButton extends StatelessWidget {
  const ProductNameLanguagesButton({
    super.key,
    required this.expanded,
    required this.onPressed,
  });

  final bool expanded;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: (expanded ? 'pd_hide_other_languages' : 'pd_show_other_languages').tr,
    isSelected: expanded,
    icon: const Icon(Icons.translate),
    selectedIcon: const Icon(Icons.keyboard_arrow_up_rounded),
    onPressed: onPressed,
  );
}
