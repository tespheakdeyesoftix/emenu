import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../shared/dialog_action_bar.dart';
import '../core/register_database.dart';
import '../core/store_discovery.dart';
import '../core/store_transport.dart';
import '../features/register/register_controller.dart';
import '../shared/detail_dialog.dart';
import '../shared/forms/app_selection_field.dart';
import '../shared/forms/app_text_field.dart';

import 'nearby_store_picker.dart';
import 'pairing_qr_card.dart';
import 'pairing_scan_dialog.dart';
import 'shared_widgets.dart';
import 'till_approval_dialog.dart';

class StoreDeviceDialog extends StatefulWidget {
  const StoreDeviceDialog.server(this.controller, {super.key}) : _server = true;
  const StoreDeviceDialog.client(this.controller, {super.key})
    : _server = false;

  final RegisterController controller;
  final bool _server;

  @override
  State<StoreDeviceDialog> createState() => _StoreDeviceDialogState();
}

class _StoreDeviceDialogState extends State<StoreDeviceDialog> {
  late final TextEditingController code;
  late final TextEditingController label;
  List<String> addresses = [];
  List<StoreDevice> devices = [];
  String? address;
  StoreInvitation? invitation;
  DateTime? invitationExpires;
  String? scannedAddress;
  NearbyStore? nearby;
  Timer? approvalTimer;
  String approvalList = '';
  late final String? ownerId;
  late final RegisterInstallation? installation;
  bool get canManage {
    final current = register.installation.value;
    return installation != null &&
        register.canAccessSettings &&
        register.operator.value?.id == ownerId &&
        current?.businessId == installation?.businessId &&
        current?.branchId == installation?.branchId &&
        current?.profileId == installation?.profileId;
  }

  bool get canPair =>
      canManage && !register.hosting.value && !register.paired.value;

  RegisterController get register => widget.controller;

  @override
  void initState() {
    super.initState();
    ownerId = register.operator.value?.id;
    installation = register.installation.value;
    if (widget._server) {
      approvalTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        final pending =
            register.network.host?.pendingApprovals.map((r) => r.hash).join() ??
            '';
        if (mounted && pending != approvalList) {
          setState(() => approvalList = pending);
        }
      });
      if (register.hosting.value) _load();
    } else {
      code = TextEditingController();
      label = TextEditingController();
    }
  }

  Future<void> _load() async {
    if (!canManage) return;
    try {
      final choices = (await register.network.addresses())
          .where((ip) => !ip.startsWith('127.') && ip != '0.0.0.0')
          .toList();
      final active = await register.network.host?.devices() ?? <StoreDevice>[];
      if (!mounted || !canManage || !register.hosting.value) return;
      setState(() {
        addresses = choices;
        final next = choices.contains(address) ? address : choices.firstOrNull;
        if (address != next) invitation = null;
        address = next;
        devices = active;
      });
    } catch (error) {
      if (mounted && canManage) register.showError(error);
    }
  }

  Future<void> _enable() async {
    if (!canManage || register.paired.value || register.busy.value) return;
    await register.setupOfflineServer();
    if (mounted && register.hosting.value) await _load();
  }

  Future<void> _reset() async {
    if (!canManage || register.busy.value) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('reset_offline_server'.tr),
        content: Text('reset_offline_server_confirm'.tr),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
          RegisterButton(
            'reset_offline_server',
            onPressed: () => Navigator.pop(context, true),
          ),
        ]),
      ),
    );
    if (!mounted ||
        !canManage ||
        register.paired.value ||
        register.busy.value ||
        confirmed != true) {
      return;
    }
    await register.resetOfflineServer();
    if (!mounted || !canManage || register.hosting.value) return;
    setState(() {
      invitation = null;
      invitationExpires = null;
      addresses = [];
      devices = [];
      address = null;
    });
  }

  Future<void> _pair() async {
    if (!canPair || register.busy.value) return;
    final name = label.text;
    if (name.trim().isEmpty) {
      register.message.value = 'TILL_NAME_REQUIRED';
      return;
    }
    var pairingCode = code.text;
    if (pairingCode.trim().isEmpty) {
      register.message.value = 'PAIRING_CODE_REQUIRED';
      return;
    }
    try {
      if (nearby case final selected?) {
        pairingCode = selected
            .useAddress(StoreInvitation.parse(pairingCode))
            .encode();
      }
    } on FormatException catch (error) {
      register.showError(error);
      return;
    }
    await register.pairStore(pairingCode, name);
    if (mounted &&
        canManage &&
        register.paired.value &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _scan() async {
    if (!canPair || register.busy.value) return;
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PairingScanDialog()),
    );
    if (!mounted || !canPair || value == null) return;
    final parsed = StoreInvitation.parse(value);
    setState(() {
      code.text = parsed.encode();
      scannedAddress = parsed.endpoint.uri.host;
    });
  }

  Future<void> _revoke(StoreDevice device) async {
    if (!canManage || register.busy.value) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(device.name),
        content: Text('revoke_till'.tr),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('back'.tr),
          ),
          RegisterButton(
            'remove',
            onPressed: () => Navigator.pop(context, true),
          ),
        ]),
      ),
    );
    if (confirmed != true || !mounted || !canManage || register.busy.value) {
      return;
    }
    await register.revokeStoreDevice(device.id);
    await _load();
  }

  @override
  void dispose() {
    approvalTimer?.cancel();
    if (!widget._server) {
      code.dispose();
      label.dispose();
    }
    super.dispose();
  }

  void _createInvitation() {
    final host = register.network.host;
    final ip = address;
    final setup = installation;
    if (!canManage ||
        register.busy.value ||
        host == null ||
        ip == null ||
        setup == null) {
      return;
    }
    setState(() {
      invitation = host.invitation(
        ip,
        setup: StorePairingSetup(
          businessId: setup.businessId,
          businessSlug: setup.businessSlug,
          branchId: setup.branchId,
          profileId: setup.profileId,
        ),
      );
      invitationExpires = DateTime.now().add(const Duration(minutes: 5));
    });
  }

  List<Widget> _serverControls(bool busy) {
    if (register.paired.value) return [Text('paired_till'.tr)];

    final hosting = register.hosting.value;
    final active = register.storeOperations;
    final pending = register.storeAuthorityPending;
    final currentInvitation = invitation;
    return [
      Text((!hosting && !pending && register.context['store_authority_required'] != true
          ? 'direct_online_sales_mode'
          : 'offline_server_intro').tr),
      if (!hosting)
        RegisterButton('setup_offline_server', onPressed: busy ? null : _enable)
      else ...[
        if (active && !pending)
          Text('offline_server_ready'.tr)
        else if (!active)
          RegisterButton(
            'enable_store_operations',
            onPressed: busy ? null : register.enableOfflineOperations,
          ),
        if (active && !pending && canManage)
          for (final request in register.network.host!.pendingApprovals) ...[
            Text('${request.label}\n${request.verification}'),
            Text('approve_matching_till'.tr),
            Wrap(
              children: [
                for (final allow in [false, true])
                  TextButton(
                    onPressed: () {
                      if (!canManage ||
                          !register.storeOperations ||
                          register.busy.value) {
                        return;
                      }
                      final setup = installation!;
                      register.network.host?.decideApproval(
                        request,
                        allow: allow,
                        setup: StorePairingSetup(
                          businessId: setup.businessId,
                          businessSlug: setup.businessSlug,
                          branchId: setup.branchId,
                          profileId: setup.profileId,
                        ),
                      );
                      setState(() {});
                    },
                    child: Text((allow ? 'allow_pairing' : 'deny_pairing').tr),
                  ),
              ],
            ),
          ],
        if (pending) RegisterNotice('STORE_AUTHORITY_PENDING'),
        if (addresses.isNotEmpty)
          AppSelectionField<String>(
            initialValue: address,
            decoration: InputDecoration(labelText: 'store_address'.tr),
            items: addresses
                .map((ip) => DropdownMenuItem(value: ip, child: Text(ip)))
                .toList(),
            onChanged: (value) => setState(() {
              address = value;
              invitation = null;
            }),
          )
        else
          Text('pairing_no_network'.tr),
        RegisterButton(
          'new_pairing_code',
          onPressed: busy || address == null ? null : _createInvitation,
        ),
        if (currentInvitation != null)
          PairingQrCard(
            key: ObjectKey(currentInvitation),
            invitation: currentInvitation,
            expiresAt: invitationExpires!,
            isAvailable: () =>
                canManage &&
                register.network.host?.invitationActive(currentInvitation) ==
                    true,
          ),
        TextButton.icon(
          icon: const Icon(Icons.refresh),
          label: Text('refresh'.tr),
          onPressed: busy ? null : _load,
        ),
      ],
      if (hosting || active || pending)
        OutlinedButton(
          onPressed: busy ? null : _reset,
          child: Text('reset_offline_server'.tr),
        ),
      if (hosting)
        for (final device in devices)
          ListTile(
            title: Text(device.name),
            leading: const Icon(Icons.point_of_sale_outlined),
            trailing: IconButton(
              tooltip: 'revoke_till'.tr,
              icon: const Icon(Icons.link_off),
              onPressed: busy ? null : () => _revoke(device),
            ),
          ),
    ];
  }

  List<Widget> _clientControls(BuildContext context, bool busy) {
    if (register.paired.value) {
      return [
        Text('paired_till'.tr),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(register.online.value ? Icons.link : Icons.link_off),
          title: Text(
            (register.online.value ? 'store_connected' : 'store_disconnected')
                .tr,
          ),
        ),
      ];
    }
    if (register.hosting.value) return [Text('client_on_main_register'.tr)];

    final cameraSupported = switch (Theme.of(context).platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      _ => false,
    };
    return [
      Text('pairing_network_hint'.tr),
      NearbyStorePicker(
        selected: nearby,
        enabled: !busy,
        onChanged: (store) => setState(() => nearby = store),
      ),
      if (cameraSupported)
        OutlinedButton.icon(
          icon: const Icon(Icons.qr_code_scanner),
          label: Text('pairing_scan_qr'.tr),
          onPressed: busy ? null : _scan,
        )
      else
        Text('pairing_desktop_hint'.tr),
      AppTextField(
        key: const ValueKey('pairing-till-name'),
        controller: label,
        decoration: InputDecoration(labelText: 'till_label'.tr),
        maxLength: 64,
        enabled: !busy,
      ),
      AppTextField(
        key: const ValueKey('pairing-code'),
        controller: code,
        decoration: InputDecoration(labelText: 'pairing_code'.tr),
        autocorrect: false,
        enableSuggestions: false,
        enabled: !busy,
        maxLength: StoreInvitation.maxLength,
        onChanged: (_) {
          if (scannedAddress != null) {
            setState(() => scannedAddress = null);
          }
        },
      ),
      if (nearby case final store?)
        OutlinedButton(
          onPressed: busy
              ? null
              : () async {
                  final name = label.text.trim();
                  if (name.isEmpty) {
                    register.message.value = 'TILL_NAME_REQUIRED';
                    return;
                  }
                  final invite = await showDialog<StoreInvitation>(
                    context: context,
                    builder: (_) =>
                        TillApprovalDialog(store: store, label: name),
                  );
                  if (!mounted || !canPair || invite == null) return;
                  code.text = invite.encode();
                  await _pair();
                },
          child: Text('request_pairing'.tr),
        ),
      if (scannedAddress != null)
        Text('pairing_scanned'.trParams({'address': scannedAddress!})),
      RegisterButton('pair_till', onPressed: busy ? null : _pair),
    ];
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final allowed = canManage;
    final busy = allowed && register.busy.value;
    return ResponsiveFormDialog(
      canPop: !busy,
      title: Text((widget._server ? 'offline_pos_server' : 'store_client').tr),
      content: allowed
          ? SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    if (register.message.value case final message?)
                      RegisterNotice(message),
                    ...(widget._server
                        ? _serverControls(busy)
                        : _clientControls(context, busy)),
                  ],
                ),
              ),
            )
          : Text('OWNER_REQUIRED'.tr),
      actions: [
        if (!usesFullScreenDetail(context))
          TextButton(
            onPressed: busy ? null : () => Navigator.of(context).pop(),
            child: Text('close'.tr),
          ),
      ],
    );
  });
}
