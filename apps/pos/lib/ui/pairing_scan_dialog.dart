import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/store_transport.dart';
import '../shared/code_scan_camera.dart';

class PairingScanDialog extends StatefulWidget {
  const PairingScanDialog({super.key});

  @override
  State<PairingScanDialog> createState() => _PairingScanDialogState();
}

class _PairingScanDialogState extends State<PairingScanDialog> {
  bool _completed = false;
  bool _invalid = false;

  void _scan(String value) {
    if (_completed || !mounted || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    try {
      final invitation = StoreInvitation.parse(value);
      _completed = true;
      Navigator.pop(context, invitation.encode());
    } on FormatException {
      if (!_invalid) setState(() => _invalid = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('pairing_scan_qr'.tr)),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: CodeScanCamera(
              onScan: _scan,
              enabled: !_completed,
              formats: const [BarcodeFormat.qrCode],
              hintKey: 'pairing_scan_hint',
              permissionKey: 'pairing_camera_permission',
              unavailableKey: 'pairing_camera_unavailable',
            ),
          ),
          if (_invalid)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'INVALID_PAIRING_CODE'.tr,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('pairing_enter_code'.tr),
            ),
          ),
        ],
      ),
    ),
  );
}
