import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../product_controller.dart';

class ProductCountChips extends StatelessWidget {
  const ProductCountChips(this.controller, {super.key});
  final ProductController controller;
  static const choices = [
    ('all', Icons.inventory_2_outlined, Colors.blueGrey),
    ('published', Icons.visibility_outlined, Colors.green),
    ('unpublished', Icons.visibility_off_outlined, Colors.orange),
    ('favorite', Icons.star_outline_rounded, Colors.amber),
    ('missing_photo', Icons.hide_image_outlined, Colors.pink),
    ('no_price', Icons.money_off_rounded, Colors.red),
    ('multiple_price', Icons.sell_outlined, Colors.indigo),
    ('modifiers', Icons.tune_rounded, Colors.teal),
  ];
  @override
  Widget build(BuildContext context) => Obx(() {
    if (controller.counts.isEmpty) return const SizedBox.shrink();
    final behavior = ScrollConfiguration.of(context);
    return ScrollConfiguration(
      behavior: behavior.copyWith(
        dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (key, icon, hue) in choices)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 8),
                child: ChoiceChip(
                  avatar: Icon(
                    icon,
                    size: 17,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? hue.shade200
                        : hue.shade800,
                  ),
                  label: Text(
                    '${('pd_chip_$key').tr}  ${controller.counts[key] ?? 0}',
                  ),
                  showCheckmark: false,
                  selected: controller.chip.value == key,
                  backgroundColor: hue.withValues(alpha: .07),
                  selectedColor: hue.withValues(alpha: .22),
                  onSelected: (_) => controller.selectChip(key),
                ),
              ),
          ],
        ),
      ),
    );
  });
}
