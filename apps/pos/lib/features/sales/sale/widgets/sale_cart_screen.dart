import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'sale_cart.dart';

/// Shared full-screen cart for saved bills and the compact catalog footer.
class SaleCartScreen extends StatelessWidget {
  const SaleCartScreen({
    super.key,
    this.onAddProducts,
    this.onBack,
    this.onOrderFinished,
  });

  final VoidCallback? onAddProducts;
  final VoidCallback? onBack;
  final VoidCallback? onOrderFinished;

  @override
  Widget build(BuildContext context) {
    void closeCart() {
      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    }

    final showProducts = onAddProducts ?? closeCart;
    return PopScope(
      canPop: onBack == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack?.call();
      },
      child: Scaffold(
        key: const ValueKey('sale-cart-modal'),
        appBar: AppBar(
          leading: BackButton(onPressed: onBack),
          title: Text('cart_current_order'.tr),
          actions: [
            IconButton(
              tooltip: 'cart_add_products'.tr,
              icon: const Icon(Icons.add),
              onPressed: showProducts,
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: SaleCart(
              onOrderFinished: onOrderFinished ?? closeCart,
              onNewOrderStarted: showProducts,
              onAddProducts: showProducts,
              sheetHeader: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
  }
}
