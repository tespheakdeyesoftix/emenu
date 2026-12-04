import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../sale_controller.dart';
import 'sale_screen_settings.dart';
import 'widgets/cart_footer.dart';
import 'widgets/product_catalog.dart';
import 'widgets/sale_cart.dart';
import 'widgets/sale_cart_screen.dart';

class SellView extends GetView<SaleController> {
  const SellView({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: LayoutBuilder(
      builder: (context, box) {
        final desktop =
            MediaQuery.sizeOf(context).width >= 800 && box.maxWidth >= 650;
        final catalog = ProductCatalog(showActionDock: desktop);
        const cart = SaleCart();
        return desktop
            ? _DesktopSale(
                availableWidth: box.maxWidth,
                catalog: catalog,
                cart: cart,
              )
            : Obx(
                () => _CompactSale(
                  catalog: catalog,
                  hasItems: controller.service.cart.isNotEmpty,
                ),
              );
      },
    ),
  );
}

class _DesktopSale extends GetView<SaleController> {
  const _DesktopSale({
    required this.availableWidth,
    required this.catalog,
    required this.cart,
  });
  final Widget catalog, cart;

  final double availableWidth;

  @override
  Widget build(BuildContext context) => Obx(() {
    final settings = controller.screenSettings;
    final left = settings.cartPosition == SaleCartPosition.left;
    final products = Expanded(
      key: const ValueKey('sale-catalog-panel'),
      child: catalog,
    );
    final order = SizedBox(
      key: const ValueKey('sale-order-panel'),
      width: settings.effectiveOrderWidth(availableWidth),
      child: Padding(
        padding: left
            ? const EdgeInsets.only(right: 4)
            : const EdgeInsets.only(left: 4),
        child: cart,
      ),
    );
    return Row(
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        left ? order : products,
        const VerticalDivider(width: 16, thickness: 1),
        left ? products : order,
      ],
    );
  });
}

class _CompactSale extends StatefulWidget {
  const _CompactSale({required this.catalog, required this.hasItems});
  final Widget catalog;
  final bool hasItems;

  @override
  State<_CompactSale> createState() => _CompactSaleState();
}

class _CompactSaleState extends State<_CompactSale> {
  bool _modalOpen = false;

  Future<void> _openCart() async {
    if (_modalOpen) return;
    final present = Get.find<SaleController>().service.onOpenBillCart;
    if (MediaQuery.sizeOf(context).width < 800 && present != null) {
      present();
      return;
    }
    _modalOpen = true;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => const SaleCartScreen(),
        ),
      );
    } finally {
      _modalOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Expanded(child: widget.catalog),
      if (widget.hasItems) CartFooter(onOpenCart: _openCart),
    ],
  );
}
