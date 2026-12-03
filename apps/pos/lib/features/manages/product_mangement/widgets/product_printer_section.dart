import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../product_detail_controller.dart';
import 'product_detail_section.dart';

class ProductPrinterSection extends StatelessWidget {
  const ProductPrinterSection(
    this.controller, {
    required this.showSaveError,
    super.key,
  });

  final ProductDetailController controller;
  final VoidCallback showSaveError;

  @override
  Widget build(BuildContext context) => Obx(() {
    final kitchen = controller.printersOf(ProductPrinterKind.kitchen);
    final labels = controller.printersOf(ProductPrinterKind.label);
    final editable = controller.editable;
    final choosing =
        controller.choosingKitchenPrinter.value && !controller.sendsToKitchen;
    final theme = Theme.of(context);
    return ProductDetailSection(
      'pd_printers',
      Icons.print_outlined,
      count: [
        ...kitchen,
        ...labels,
      ].where((p) => productFlag(p['selected'])).length,
      children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('pd_send_kitchen'.tr),
          subtitle: choosing ? Text('pd_choose_kitchen_printer'.tr) : null,
          value: controller.sendsToKitchen || choosing,
          onChanged:
              editable && (kitchen.isNotEmpty || controller.sendsToKitchen)
              ? (value) async {
                  await controller.setSendToKitchen(value);
                  showSaveError();
                }
              : null,
        ),
        for (final (kind, rows, heading, empty) in [
          (
            ProductPrinterKind.kitchen,
            kitchen,
            'pd_kitchen_printers',
            'pd_no_kitchen',
          ),
          (
            ProductPrinterKind.label,
            labels,
            'pd_label_printers',
            'pd_no_labels',
          ),
        ]) ...[
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(heading.tr, style: theme.textTheme.titleSmall),
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(empty.tr, style: theme.textTheme.bodySmall),
            ),
          for (final printer in rows)
            SwitchListTile.adaptive(
              key: ValueKey(printer['id']),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(printer['name'] as String),
              value: productFlag(printer['selected']),
              onChanged: editable
                  ? (value) async {
                      await controller.setPrinterSelected(
                        kind,
                        printer['id'] as String,
                        value,
                      );
                      showSaveError();
                    }
                  : null,
            ),
        ],
      ],
    );
  });
}
