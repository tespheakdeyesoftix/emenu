import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../sale_controller.dart';
import 'widgets/cart_footer.dart';
import 'widgets/product_catalog.dart';
import 'widgets/sale_cart.dart';
import 'sale_service.dart' show HeldBillMethods;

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
                  billId: controller.service.activeBillId,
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

class _CompactSale extends StatefulWidget {
  const _CompactSale({
    required this.catalog,
    required this.billId,
    required this.hasItems,
  });
  final Widget catalog;
  final String? billId;
  final bool hasItems;

  @override
  State<_CompactSale> createState() => _CompactSaleState();
}

class _CompactSaleState extends State<_CompactSale> {
  Timer? _autoOpen;
  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    _scheduleForEditedOrder();
  }

  @override
  void didUpdateWidget(_CompactSale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.billId != oldWidget.billId) _scheduleForEditedOrder();
  }

  void _scheduleForEditedOrder() {
    _autoOpen?.cancel();
    final id = widget.billId;
    if (id == null || _sheetOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.billId != id || _sheetOpen) return;
      _autoOpen = Timer(const Duration(milliseconds: 750), () {
        if (mounted &&
            widget.billId == id &&
            ModalRoute.isCurrentOf(context) == true) {
          _openCart();
        }
      });
    });
  }

  Future<void> _openCart() async {
    _autoOpen?.cancel();
    if (_sheetOpen) return;
    _sheetOpen = true;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        enableDrag: false,
        builder: (_) => const _CartSheet(),
      );
    } finally {
      _sheetOpen = false;
    }
  }

  @override
  void dispose() {
    _autoOpen?.cancel();
    super.dispose();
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

class _CartSheet extends StatelessWidget {
  const _CartSheet();

  static const initialSize = .75;

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    initialChildSize: initialSize,
    minChildSize: 0,
    maxChildSize: 1,
    snap: true,
    snapSizes: const [.25, .5, initialSize],
    expand: false,
    shouldCloseOnMinExtent: true,
    builder: (context, scroll) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: SaleCart(
          scrollController: scroll,
          onOrderFinished: () => Navigator.of(context).pop(),
          sheetHeader: Row(
            children: [
              Expanded(
                child: Text(
                  'cart_current_order'.tr,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'cart_add_products'.tr,
                icon: const Icon(Icons.add),
                onPressed: () => Navigator.of(context).pop(),
              ),
              CloseButton(onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        ),
      ),
    ),
  );
}
