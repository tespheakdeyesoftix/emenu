import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../sale_controller.dart';
import '../../../core/pos_api.dart';
import 'widgets/product_catalog.dart';
import 'widgets/sale_cart.dart';

class SellView extends GetView<SaleController> {
  const SellView({
    super.key,
    this.orderPanel,
    this.onProductSelected,
    this.orderQuantities = const {},
  });
  final Widget? orderPanel;
  final ValueChanged<Json>? onProductSelected;
  final Map<String, num> orderQuantities;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: LayoutBuilder(
      builder: (context, box) {
        final desktop = box.maxWidth >= 650;
        final catalog = ProductCatalog(
          showActionDock: desktop && orderPanel == null,
          onProductSelected: onProductSelected,
          orderQuantities: orderQuantities,
        );
        final cart = orderPanel ?? const SaleCart();
        return desktop
            ? _DesktopSale(
                availableWidth: box.maxWidth,
                catalog: catalog,
                cart: cart,
              )
            : _CompactSale(
                catalog: catalog,
                cart: cart,
                editing: orderPanel != null,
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
  Widget build(BuildContext context) => Obx(
    () => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: catalog),
        const VerticalDivider(width: 16, thickness: 1),
        SizedBox(
          key: const ValueKey('sale-order-panel'),
          width: controller.screenSettings.effectiveOrderWidth(availableWidth),
          child: Padding(
            padding: const EdgeInsetsDirectional.only(start: 4),
            child: cart,
          ),
        ),
      ],
    ),
  );
}

class _CompactSale extends StatelessWidget {
  const _CompactSale({
    required this.catalog,
    required this.cart,
    required this.editing,
  });
  final Widget catalog, cart;
  final bool editing;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    initialIndex: editing ? 1 : 0,
    child: Column(
      children: [
        TabBar(
          tabs: [
            Tab(text: 'sell'.tr),
            Tab(text: (editing ? 'server_order_cart' : 'pay').tr),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(child: TabBarView(children: [catalog, cart])),
      ],
    ),
  );
}
