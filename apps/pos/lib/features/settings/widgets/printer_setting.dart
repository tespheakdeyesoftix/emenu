import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/dialog_action_bar.dart';
import '../../printing/receipt_printer.dart';
import '../../../shared/detail_dialog.dart';
import '../setting_controller.dart';
import 'discover_printer_dialog_widget.dart';
import 'printer_test_button.dart';

class PrinterSetting extends StatefulWidget {
  const PrinterSetting({super.key, required this.controller});
  final SettingController controller;
  @override
  State<PrinterSetting> createState() => _PrinterSettingState();
}

class _PrinterSettingState extends State<PrinterSetting> {
  SettingController get controller => widget.controller;
  @override
  void initState() {
    super.initState();
    controller.load(refresh: true);
  }

  Future<void> assign(String id) async {
    final scope = controller.service.scope;
    final selected = await showResponsiveDialog<List<ReceiptPrinterSettings>>(
      context: context,
      builder: (_) =>
          DiscoverPrinterDialogWidget(initial: controller.mappings[id] ?? []),
    );
    if (selected != null && mounted) {
      await controller.assign(scope, id, selected);
    }
  }

  Future<void> rename(String id, ReceiptPrinterSettings device) async {
    final scope = controller.service.scope;
    var alias = device.alias ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('kot_printer_alias'.tr),
        content: TextFormField(
          initialValue: alias,
          maxLength: 80,
          autofocus: true,
          decoration: InputDecoration(hintText: device.name),
          onChanged: (value) => alias = value,
        ),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('cancel'.tr),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, alias.trim()),
            child: Text('save'.tr),
          ),
        ]),
      ),
    );
    if (!mounted || result == null || scope != controller.service.scope) return;
    await controller.assign(scope, id, [
      for (final old in controller.mappings[id] ?? <ReceiptPrinterSettings>[])
        if (old.identity == device.identity)
          ReceiptPrinterSettings.fromJson({...old.toJson(), 'alias': result})
        else
          old,
    ]);
  }

  @override
  Widget build(BuildContext context) => DetailDialog(
    title: 'printer_settings'.tr,
    actions: [Obx(() => IconButton(tooltip: 'refresh'.tr,
      onPressed: controller.busy.value ? null : () => controller.load(refresh: true),
      icon: const Icon(Icons.refresh)))],
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900, maxHeight: 700),
      child: Column(
        children: [
          if (!usesFullScreenDetail(context)) Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'printer_settings'.tr,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                Obx(
                  () => IconButton(
                    tooltip: 'refresh'.tr,
                    onPressed: controller.busy.value
                        ? null
                        : () => controller.load(refresh: true),
                    icon: const Icon(Icons.refresh),
                  ),
                ),
                IconButton(
                  tooltip: 'close'.tr,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Obx(
              () => controller.busy.value && controller.printers.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        Text('printer_mapping_hint'.tr),
                        const SizedBox(height: 16),
                        if (controller.error.value != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Text(
                              controller.error.value!.tr,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                        if (controller.printers.isEmpty)
                          Text('printer_directory_empty'.tr),
                        for (final printer in controller.printers)
                          Card(
                            key: ValueKey(printer['id']),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.print_outlined),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              printer['printer_name'] as String,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleMedium,
                                            ),
                                            Text(
                                              printer['printer_type'] as String,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  for (final device
                                      in controller.mappings[printer['id']] ??
                                          <ReceiptPrinterSettings>[])
                                    ListTile(
                                      key: ValueKey(device.identity),
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      leading: usesFullScreenDetail(context) ? null : Icon(
                                        device.transport == 'network'
                                            ? Icons.lan_outlined
                                            : Icons.print_outlined,
                                      ),
                                      title: Text(device.displayName),
                                      subtitle: Text(
                                        device.transport == 'network'
                                            ? '${device.host}:${device.port}'
                                            : device.transport == 'serial'
                                            ? 'Bluetooth / Serial'
                                            : 'Windows',
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          PrinterTestButton(device: device),
                                          IconButton(
                                            tooltip: 'kot_printer_alias'.tr,
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                            ),
                                            onPressed: controller.busy.value
                                                ? null
                                                : () => rename(
                                                    printer['id'] as String,
                                                    device,
                                                  ),
                                          ),
                                          IconButton(
                                            tooltip: 'remove'.tr,
                                            icon: const Icon(Icons.close),
                                            onPressed: controller.busy.value
                                                ? null
                                                : () => controller.assign(
                                                    controller.service.scope,
                                                    printer['id'] as String,
                                                    (controller.mappings[printer['id']] ??
                                                            [])
                                                        .where(
                                                          (other) =>
                                                              other.identity !=
                                                              device.identity,
                                                        )
                                                        .toList(),
                                                  ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if ((controller.mappings[printer['id']] ?? [])
                                      .isEmpty)
                                    Text('printer_not_assigned'.tr),
                                  const SizedBox(height: 12),
                                  OutlinedButton.icon(
                                    onPressed: controller.busy.value
                                        ? null
                                        : () => assign(printer['id'] as String),
                                    icon: const Icon(Icons.add),
                                    label: Text('printer_assign'.tr),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    ),
  );
}
