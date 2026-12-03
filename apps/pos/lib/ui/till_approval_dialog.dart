import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../shared/dialog_action_bar.dart';
import '../core/pos_api.dart';
import '../core/store_discovery.dart';
import '../core/store_transport.dart';

class TillApprovalDialog extends StatefulWidget {
  const TillApprovalDialog({
    super.key,
    required this.store,
    required this.label,
  });
  final NearbyStore store;
  final String label;

  @override
  State<TillApprovalDialog> createState() => _TillApprovalDialogState();
}

class _TillApprovalDialogState extends State<TillApprovalDialog> {
  final secret = storeSecret();
  late final client = StoreClient(widget.store.endpoint);
  StoreInvitation? approved;
  String? error;

  @override
  void initState() {
    super.initState();
    _waitForOwner();
  }

  Future<void> _waitForOwner() async {
    final expires = DateTime.now().add(const Duration(minutes: 3));
    var start = true;
    try {
      while (mounted && DateTime.now().isBefore(expires)) {
        final reply = await client.approvalStatus(
          secret,
          widget.label,
          start: start,
        );
        if (!mounted) return;
        start = false;
        if (reply['status'] == 'approved') {
          final setup = StorePairingSetup.fromJson(jsonObject(reply['setup']));
          setState(
            () => approved = StoreInvitation(
              widget.store.endpoint,
              secret,
              setup: setup,
            ),
          );
          return;
        }
        if (reply['status'] != 'pending') {
          setState(() => error = 'PAIRING_DENIED');
          return;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (mounted) setState(() => error = 'PAIRING_EXPIRED');
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is PosApiError
              ? (e.status == 404 ? 'PAIRING_APPROVAL_UNSUPPORTED' : e.code)
              : 'INVALID_PAIRING_CODE',
        );
      }
    }
  }

  @override
  void dispose() {
    client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('request_pairing'.tr),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.store.name),
        Text(
          pairingVerification(
            widget.store.endpoint.fingerprint,
            storeCredentialHash(secret),
          ),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text((error ?? 'compare_pairing_numbers').tr),
      ],
    ),
    actions: dialogActions([
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
      if (approved != null)
        FilledButton(
          onPressed: () => Navigator.pop(context, approved),
          child: Text('pairing_numbers_match'.tr),
        ),
    ]),
  );
}
