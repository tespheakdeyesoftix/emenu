import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/store_discovery.dart';
import '../../core/store_transport.dart';
import '../../shared/forms/app_text_field.dart';
import '../../ui/pairing_scan_dialog.dart';
import '../../ui/nearby_store_picker.dart';
import '../login_service.dart';
import 'login_status.dart';

class PairFromLoginDialog extends StatefulWidget {
  const PairFromLoginDialog({super.key, required this.service});
  final LoginService service;

  @override
  State<PairFromLoginDialog> createState() => _PairFromLoginDialogState();
}

class _PairFromLoginDialogState extends State<PairFromLoginDialog> {
  final code = TextEditingController();
  final label = TextEditingController();
  final account = TextEditingController();
  final password = TextEditingController();
  StoreInvitation? invitation;
  NearbyStore? nearby;
  String? error;
  bool busy = false;

  void _readCode(String value) {
    setState(() {
      invitation = null;
      error = null;
      if (value.trim().isEmpty) return;
      try {
        final parsed = StoreInvitation.parse(value);
        if (parsed.setup == null) {
          error = 'pairing_new_qr_required';
        } else {
          invitation = parsed;
        }
      } on FormatException {
        error = 'INVALID_PAIRING_CODE';
      }
    });
  }

  Future<void> _scan() async {
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PairingScanDialog()),
    );
    if (!mounted || value == null) return;
    code.text = value;
    _readCode(value);
  }

  Future<void> _pair() async {
    if (busy || invitation == null || widget.service.register.busy.value) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    var done = false;
    await widget.service.register.run(() async {
      final invite = nearby?.useAddress(invitation!) ?? invitation!;
      await widget.service.pairFromLogin(
        code: invite.encode(),
        label: label.text,
        identifier: account.text,
        password: password.text,
      );
      done = true;
    }, showLoading: false);
    if (!mounted) return;
    if (done) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        busy = false;
        error = widget.service.register.message.value;
      });
    }
  }

  @override
  void dispose() {
    for (final field in [code, label, account, password]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = const {
      TargetPlatform.android,
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }.contains(Theme.of(context).platform);
    final setup = invitation?.setup;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text('pairing_first_open'.tr),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text('pairing_first_open_hint'.tr),
                NearbyStorePicker(
                  selected: nearby,
                  enabled: !busy,
                  onChanged: (store) => setState(() {
                    nearby = store;
                    error = null;
                  }),
                ),
                if (camera)
                  OutlinedButton.icon(
                    onPressed: busy ? null : _scan,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: Text('pairing_scan_qr'.tr),
                  )
                else
                  Text('pairing_desktop_hint'.tr),
                AppTextField(
                  key: const ValueKey('setup-pairing-code'),
                  controller: code,
                  label: 'pairing_code',
                  enabled: !busy,
                  maxLength: StoreInvitation.maxLength,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: _readCode,
                ),
                if (setup != null)
                  Text(
                    'pairing_business_preview'.trParams({
                      'business': setup.businessSlug,
                      'id': setup.businessId,
                    }),
                  ),
                AppTextField(
                  key: const ValueKey('setup-pairing-name'),
                  controller: label,
                  label: 'till_label',
                  maxLength: 64,
                  enabled: !busy,
                ),
                AppTextField(
                  key: const ValueKey('setup-pairing-account'),
                  controller: account,
                  label: 'activation_identifier',
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                ),
                AppTextField(
                  key: const ValueKey('setup-pairing-password'),
                  controller: password,
                  label: 'password',
                  obscureText: true,
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _pair(),
                ),
                LoginStatus(message: error),
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.of(context).pop(),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: busy || setup == null ? null : _pair,
            child: Text('pair_till'.tr),
          ),
        ],
      ),
    );
  }
}
