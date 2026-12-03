import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../helpers/helper.dart';
import '../../sale_controller.dart';

class QuickAddOpenProductMenu extends GetView<SaleController> {
  const QuickAddOpenProductMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final service = controller.service;
    return Obx(
      () => PopupMenuButton<String>(
        enabled: service.cartEditable,
        tooltip: 'quick_add_open_product'.tr,
        position: PopupMenuPosition.under,
        icon: const SizedBox.square(
          dimension: 24,
          child: Stack(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Icon(Icons.bolt_rounded, size: 21),
              ),
              Positioned(right: 0, bottom: 1, child: Icon(Icons.add, size: 12)),
            ],
          ),
        ),
        itemBuilder: (_) {
          final products = service.filterProducts(
            sortForDisplay: true,
            term: '',
            openProductsOnly: true,
          );
          final language = controller.screenSettings.languageCode(
            Get.locale?.languageCode ?? 'km',
          );
          return [
            if (products.isEmpty)
              PopupMenuItem(enabled: false, child: Text('no_open_products'.tr)),
            for (final product in products)
              PopupMenuItem(
                value: product['id'] as String,
                child: Text(catalogLabel(product, language: language)),
              ),
          ];
        },
        onSelected: (id) {
          final product = service
              .filterProducts(term: '', openProductsOnly: true)
              .firstWhereOrNull((row) => row['id'] == id);
          if (product != null) controller.addProduct(context, product);
        },
      ),
    );
  }
}
