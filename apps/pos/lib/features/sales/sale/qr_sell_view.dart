import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../../helpers/helper.dart';
import '../../../shared/register_toast.dart';
import '../sale_controller.dart';
import 'widgets/product_scan_camera.dart';
import 'widgets/sale_cart.dart';

class QrSellView extends StatefulWidget {
  const QrSellView({super.key});

  @override
  State<QrSellView> createState() => _QrSellViewState();
}

class _QrSellViewState extends State<QrSellView> {
  final _clock = Stopwatch()..start();
  String? _lastCode;
  Duration _lastSeen = Duration.zero;
  bool _adding = false;
  String? _feedback;
  bool _scanFailed = false;

  SaleController get controller => Get.find<SaleController>();

  Future<void> _scan(String input) async {
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    final code = input.trim();
    if (code.isEmpty) return;
    final now = _clock.elapsed;
    final repeated =
        code == _lastCode &&
        now - _lastSeen < const Duration(milliseconds: 1200);
    _lastCode = code;
    _lastSeen = now;
    final service = controller.service;
    if (repeated || _adding || !service.cartEditable) return;
    // Resolve the exact product code within this profile's catalog, regardless
    // of the folder, search, or favourites currently displayed in Sell.
    final product = service.productByCode(code);
    if (product == null) {
      setState(() {
        _scanFailed = true;
        _feedback = 'qr_sell_not_found'.trParams({'code': code});
      });
      return;
    }
    _adding = true;
    final generation = service.billGeneration;
    final quantity = service.cart.fold<num>(
      0,
      (sum, line) => sum + line.quantity,
    );
    try {
      await controller.addProduct(context, product);
      if (!mounted || generation != service.billGeneration) return;
      final next = service.cart.fold<num>(
        0,
        (sum, line) => sum + line.quantity,
      );
      if (next > quantity) {
        HapticFeedback.lightImpact();
        setState(() {
          _scanFailed = false;
          _feedback = 'qr_sell_added'.trParams({
            'product': catalogLabel(product),
          });
        });
      }
    } finally {
      _adding = false;
      // Do not immediately rescan the code after closing an options dialog.
      _lastSeen = _clock.elapsed;
    }
  }

  @override
  void dispose() {
    _clock.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('qr_sell'.tr)),
    body: SafeArea(
      top: false,
      child: Obx(() {
        final service = controller.service;
        final message = service.commandPending.value
            ? 'STORE_COMMAND_PENDING'
            : service.message.value;
        return RegisterToastHost(
          message: message,
          onDismissed: (value) {
            if (service.message.value == value) service.message.value = null;
          },
          child: LayoutBuilder(
            builder: (context, bounds) => Column(
              children: [
                SizedBox(
                  key: const ValueKey('qr-sell-camera'),
                  height: bounds.maxHeight * .35,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ProductScanCamera(
                        enabled: service.cartEditable,
                        onScan: _scan,
                      ),
                      if (_feedback != null)
                        Positioned(
                          bottom: 8,
                          left: 12,
                          right: 12,
                          child: IgnorePointer(
                            child: Semantics(
                              liveRegion: true,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: _scanFailed
                                      ? Theme.of(context).colorScheme.error
                                      : Colors.black87,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text(
                                    _feedback!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: SaleCart(
                      sheetHeader: const SizedBox.shrink(),
                      alwaysPinFooter: true,
                      onOrderFinished: () {
                        if (context.mounted &&
                            ModalRoute.of(context)?.isCurrent == true) {
                          Navigator.of(context).pop();
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    ),
  );
}
