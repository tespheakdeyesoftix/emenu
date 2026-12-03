import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/dialog_action_bar.dart';
import '../../../core/device_mode.dart';
import '../../register/register_controller.dart';
import 'settings_row.dart';

class DeviceModeCard extends StatelessWidget {
  const DeviceModeCard({super.key, required this.register});
  final RegisterController register;

  @override
  Widget build(BuildContext context) => Obx(
    () => !register.canAccessSettings
        ? const SizedBox.shrink()
        : SettingsRow(
            key: const ValueKey('device-mode-card'),
            icon: Icons.devices_outlined,
            title: 'device_mode'.tr,
            description: register.deviceMode.value.label.tr,
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => _DeviceModeDialog(register: register),
            ),
          ),
  );
}

class _DeviceModeDialog extends StatefulWidget {
  const _DeviceModeDialog({required this.register});
  final RegisterController register;
  @override
  State<_DeviceModeDialog> createState() => _DeviceModeDialogState();
}

class _DeviceModeDialogState extends State<_DeviceModeDialog> {
  late DeviceMode selected = widget.register.deviceMode.value;
  bool saving = false;
  String? error;

  Future<void> save() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.register.setDeviceMode(selected);
      if (mounted) Navigator.pop(context);
    } catch (failure) {
      if (mounted) {
        setState(() {
          saving = false;
          error = failure is FormatException
              ? failure.message.toString()
              : 'device_mode_save_failed';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !saving,
    child: AlertDialog(
      title: Text('device_mode'.tr),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('device_mode_hint'.tr),
              const SizedBox(height: 16),
              for (final mode in DeviceMode.values)
                Card(
                  clipBehavior: Clip.antiAlias,
                  color: selected == mode
                      ? Theme.of(context).colorScheme.secondaryContainer
                      : null,
                  child: ListTile(
                    key: ValueKey('device-mode-${mode.value}'),
                    leading: Icon(
                      mode == DeviceMode.pos
                          ? Icons.point_of_sale
                          : Icons.phone_android,
                    ),
                    title: Text(mode.label.tr),
                    subtitle: Text('${mode.label}_hint'.tr),
                    trailing: Icon(
                      selected == mode
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    selected: selected == mode,
                    onTap: saving
                        ? null
                        : () => setState(() => selected = mode),
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error!.tr,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        FilledButton(onPressed: saving ? null : save, child: Text('save'.tr)),
      ]),
    ),
  );
}
