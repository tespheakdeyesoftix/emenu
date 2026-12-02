import '../../../../shared/code_scan_camera.dart';

/// Product scanning uses the same lifecycle handling as device QR pairing.
class ProductScanCamera extends CodeScanCamera {
  const ProductScanCamera({super.key, required super.onScan, super.enabled})
    : super(
        hintKey: 'qr_sell_hint',
        permissionKey: 'qr_sell_camera_permission',
        unavailableKey: 'qr_sell_camera_unavailable',
      );
}
