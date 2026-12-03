import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/code_scan_camera.dart';

Future<String?> scanProductCode(BuildContext context) {
  final hasCameraSupport =
      kIsWeb ||
      const [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      ].contains(defaultTargetPlatform);
  if (hasCameraSupport) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const _ProductCodeCamera()),
    );
  }
  return showDialog<String>(
    context: context,
    builder: (_) => const _ProductCodeReaderDialog(),
  );
}

class _ProductCodeCamera extends StatefulWidget {
  const _ProductCodeCamera();

  @override
  State<_ProductCodeCamera> createState() => _ProductCodeCameraState();
}

class _ProductCodeCameraState extends State<_ProductCodeCamera> {
  bool _completed = false;
  bool _tooLong = false;

  void _onScan(String code) {
    if (_completed || !mounted || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    if (code.length > 64) {
      if (!_tooLong) setState(() => _tooLong = true);
      return;
    }
    _completed = true;
    Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('manage_scan_code'.tr)),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: CodeScanCamera(
              onScan: _onScan,
              hintKey: 'qr_sell_hint',
              permissionKey: 'qr_sell_camera_permission',
              unavailableKey: 'manage_code_camera_unavailable',
            ),
          ),
          if (_tooLong)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'manage_code_too_long'.tr,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
  );
}

class _ProductCodeReaderDialog extends StatefulWidget {
  const _ProductCodeReaderDialog();

  @override
  State<_ProductCodeReaderDialog> createState() =>
      _ProductCodeReaderDialogState();
}

class _ProductCodeReaderDialogState extends State<_ProductCodeReaderDialog> {
  final _form = GlobalKey<FormState>();
  final _input = TextEditingController();

  void _apply() {
    if (_form.currentState?.validate() == true) {
      Navigator.pop(context, _input.text.trim());
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text('manage_scan_code'.tr),
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text('manage_usb_scanner_hint'.tr),
          TextFormField(
            autofocus: true,
            controller: _input,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _apply(),
            decoration: InputDecoration(labelText: 'manage_sort_code'.tr),
            validator: (input) {
              final code = input?.trim() ?? '';
              if (code.isEmpty) return 'manage_code_required'.tr;
              return code.length > 64 ? 'manage_code_too_long'.tr : null;
            },
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
      FilledButton(onPressed: _apply, child: Text('manage_choose'.tr)),
    ],
  );
}
