import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/register_database.dart';
import '../core/store_discovery.dart';
import '../core/store_transport.dart';
import '../features/register/register_controller.dart';
import '../shared/forms/app_selection_field.dart';
import '../shared/forms/app_text_field.dart';

import 'shared_widgets.dart';
import 'nearby_store_picker.dart';
import 'pairing_qr_card.dart';
import 'pairing_scan_dialog.dart';

class StoreView extends StatefulWidget {
  const StoreView(this.controller, {super.key});

  final RegisterController controller;

  @override
  State<StoreView> createState() => _StoreViewState();
}

class _StoreViewState extends State<StoreView> {
  final code = TextEditingController();
  final label = TextEditingController();
  List<String> addresses = [];
  List<StoreDevice> devices = [];
  String? address;
  StoreInvitation? invitation;
  DateTime? invitationExpires;
  String? scannedAddress;
  NearbyStore? nearby;
  late final ownerId = register.operator.value?.id;
  late final profileId = register.installation.value?.profileId;
  bool get canManage =>
      register.canAccessSettings &&
      register.operator.value?.id == ownerId &&
      register.installation.value?.profileId == profileId;

  RegisterController get register => widget.controller;

  @override
  void initState() {
    super.initState();
    if (register.hosting.value) _load();
  }

  Future<void> _load() async {
    if (!canManage) return;
    try {
      final choices = (await register.network.addresses())
          .where((ip) => !ip.startsWith('127.') && ip != '0.0.0.0')
          .toList();
      final active = await register.network.host?.devices() ?? <StoreDevice>[];
      if (!mounted || !canManage) return;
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
    if (!canManage) return;
    await register.setupOfflineServer();
    if (register.hosting.value) await _load();
  }

  Future<void> _reset() async {
    if (!canManage || register.busy.value) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('reset_offline_server'.tr),
        content: Text('reset_offline_server_confirm'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('cancel'.tr),
          ),
          RegisterButton('reset_offline_server', onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (!mounted || !canManage || confirmed != true) return;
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
    if (!canManage || register.busy.value) return;
    if (label.text.trim().isEmpty) {
      register.message.value = 'TILL_NAME_REQUIRED';
      return;
    }
    var pairingCode = code.text;
    try {
      if (nearby case final selected?) {
        pairingCode = selected.useAddress(StoreInvitation.parse(pairingCode)).encode();
      }
    } on FormatException catch (error) {
      register.showError(error);
      return;
    }
    await register.pairStore(pairingCode, label.text);
    if (mounted && register.paired.value) Navigator.of(context).pop();
  }

  Future<void> _scan() async {
    if (!canManage || register.busy.value) return;
    final value = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const PairingScanDialog()),
    );
    if (!mounted || !canManage || value == null) return;
    final parsed = StoreInvitation.parse(value);
    setState(() {
      code.text = parsed.encode();
      scannedAddress = parsed.endpoint.uri.host;
    });
  }

  Future<void> _revoke(StoreDevice device) async {
    if (!canManage) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(device.name),
        content: Text('revoke_till'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('back'.tr),
          ),
          RegisterButton(
            'remove',
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || !canManage) return;
    await register.revokeStoreDevice(device.id);
    await _load();
  }

  @override
  void dispose() {
    code.dispose();
    label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    final host = register.hosting.value;
    final till = register.paired.value;
    final busy = register.busy.value;
    final currentInvitation = invitation;
    if (!canManage) {
      return AlertDialog(
        title: Text('store_devices'.tr),
        content: Text('OWNER_REQUIRED'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('close'.tr),
          ),
        ],
      );
    }
    final cameraSupported = switch (Theme.of(context).platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      _ => false,
    };
    return AlertDialog(
      title: Text('store_devices'.tr),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              RegisterNotice(register.message.value),
              Text('pairing_network_hint'.tr),
              if (!till && (host || register.storeOperations || register.storeAuthorityPending))
                OutlinedButton(
                  onPressed: busy ? null : _reset,
                  child: Text('reset_offline_server'.tr),
                ),
              if (till)
                Text('paired_till'.tr)
              else if (host) ...[
                if (register.storeOperations && !register.storeAuthorityPending)
                  Text('offline_server_ready'.tr)
                else if (!register.storeOperations)
                  RegisterButton(
                    'enable_store_operations',
                    onPressed: busy ? null : register.enableOfflineOperations,
                  ),
                if (register.storeAuthorityPending)
                  RegisterNotice('STORE_AUTHORITY_PENDING'),
                if (addresses.isNotEmpty)
                  AppSelectionField<String>(
                    initialValue: address,
                    decoration: InputDecoration(labelText: 'store_address'.tr),
                    items: addresses
                        .map(
                          (ip) => DropdownMenuItem(value: ip, child: Text(ip)),
                        )
                        .toList(),
                    onChanged: (value) => setState(() {
                      address = value;
                      invitation = null;
                    }),
                  ),
                if (addresses.isEmpty) Text('pairing_no_network'.tr),
                RegisterButton(
                  'new_pairing_code',
                  onPressed: busy || address == null
                      ? null
                      : () {
                          if (!canManage || register.network.host == null) {
                            return;
                          }
                          setState(() {
                            invitation = register.network.host!.invitation(
                              address!,
                              setup: StorePairingSetup(
                                businessId:
                                    register.installation.value!.businessId,
                                businessSlug:
                                    register.installation.value!.businessSlug,
                                branchId: register.installation.value!.branchId,
                                profileId:
                                    register.installation.value!.profileId,
                              ),
                            );
                            invitationExpires = DateTime.now().add(
                              const Duration(minutes: 5),
                            );
                          });
                        },
                ),
                if (currentInvitation != null)
                  PairingQrCard(
                    key: ObjectKey(currentInvitation),
                    invitation: currentInvitation,
                    expiresAt: invitationExpires!,
                    isAvailable: () =>
                        canManage &&
                        register.network.host?.invitationActive(
                              currentInvitation,
                            ) ==
                            true,
                  ),
                TextButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: Text('refresh'.tr),
                  onPressed: busy ? null : _load,
                ),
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
              ] else ...[
                RegisterButton(
                  'setup_offline_server',
                  onPressed: busy ? null : _enable,
                ),
                const Divider(),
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
                if (scannedAddress != null)
                  Text(
                    'pairing_scanned'.trParams({'address': scannedAddress!}),
                  ),
                RegisterButton('pair_till', onPressed: busy ? null : _pair),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: Text('close'.tr),
        ),
      ],
    );
  });
}
