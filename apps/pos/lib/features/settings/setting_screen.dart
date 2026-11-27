import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'setting_controller.dart';
import 'widgets/printer_setting.dart';
import 'widgets/pos_receipt_setting.dart';

class SettingScreen extends GetView<SettingController> {
  const SettingScreen({super.key});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 520,
        child: Column(
          children: [
            for (final (icon, title, hint, dialog) in [
              (
                Icons.print_outlined,
                'printer_settings',
                'printer_settings_hint',
                PrinterSetting(controller: controller),
              ),
              (
                Icons.receipt_long_outlined,
                'pos_receipt_settings',
                'pos_receipt_hint',
                PosReceiptSetting(controller: controller),
              ),
            ])
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  leading: Icon(icon, size: 32),
                  title: Text(
                    title.tr,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  subtitle: Text(hint.tr),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => dialog,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
