import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class CodeScanCamera extends StatefulWidget {
  const CodeScanCamera({
    super.key,
    required this.onScan,
    this.enabled = true,
    required this.hintKey,
    required this.permissionKey,
    required this.unavailableKey,
    this.formats = const [],
  });

  final ValueChanged<String> onScan;
  final bool enabled;
  final String hintKey, permissionKey, unavailableKey;
  final List<BarcodeFormat> formats;

  @override
  State<CodeScanCamera> createState() => _CodeScanCameraState();
}

class _CodeScanCameraState extends State<CodeScanCamera>
    with WidgetsBindingObserver {
  late final _camera = MobileScannerController(
    formats: widget.formats,
    autoStart: false,
    facing: CameraFacing.back,
    lensType: CameraLensType.normal,
    detectionSpeed: DetectionSpeed.normal,
  );
  bool _current = false;
  bool _foreground = true;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _scheduleSync();
  }

  @override
  void didUpdateWidget(CodeScanCamera oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _scheduleSync();
  }

  void _scheduleSync() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) unawaited(_syncCamera());
  });

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    // Camera permission dialogs also change lifecycle state during startup.
    if (_camera.value.hasCameraPermission) unawaited(_syncCamera());
  }

  Future<void> _syncCamera() async {
    if (_syncing) return;
    _syncing = true;
    try {
      while (mounted) {
        final run = _current && _foreground && widget.enabled;
        if (run == _camera.value.isRunning) break;
        if (run) {
          await _camera.start();
          if (_camera.value.error != null) break;
        } else {
          await _camera.stop();
        }
      }
    } on MobileScannerException {
      // The scanner renders permission and hardware errors below.
    } finally {
      _syncing = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_camera.dispose());
    super.dispose();
  }

  Widget _status(String message) => ColoredBox(
    color: Colors.black87,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          message.tr,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => MobileScanner(
    controller: _camera,
    useAppLifecycleState: false,
    tapToFocus: true,
    onDetect: (capture) {
      if (!_current || !_foreground || !widget.enabled) return;
      final code = capture.barcodes
          .map((barcode) => barcode.rawValue?.trim())
          .whereType<String>()
          .where((code) => code.isNotEmpty)
          .firstOrNull;
      if (code != null) widget.onScan(code);
    },
    placeholderBuilder: (_) => _status('customer_camera_starting'),
    errorBuilder: (_, error) => _status(
      error.errorCode == MobileScannerErrorCode.permissionDenied
          ? widget.permissionKey
          : widget.unavailableKey,
    ),
    overlayBuilder: (_, bounds) => IgnorePointer(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              widget.hintKey.tr,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                shadows: [Shadow(blurRadius: 4)],
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Container(
                width: bounds.maxWidth * .8,
                height: bounds.maxHeight * .5,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 2),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    ),
  );
}
