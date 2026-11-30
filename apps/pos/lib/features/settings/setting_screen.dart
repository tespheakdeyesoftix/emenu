import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../ui/store_view.dart';
import '../sales/sale_controller.dart';
import 'operator_admin_screen.dart';
import 'setting_controller.dart';
import 'widgets/printer_setting.dart';
import 'widgets/pos_receipt_setting.dart';
import 'widgets/kitchen_order_setting.dart';
import 'widgets/label_sticker_setting.dart';
import 'widgets/station_name_card.dart';

class SettingScreen extends GetView<SettingController> {
  const SettingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Future<void> openDialog(Widget dialog) =>
        showDialog<void>(context: context, builder: (_) => dialog);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 520,
          child: Obx(
            () => Column(
              spacing: 12,
              children: [
                for (final (icon, title, hint, open) in [
                  if (OperatorAdminScreen.canOpen(controller.service.register))
                    (
                      Icons.admin_panel_settings_outlined,
                      'admin_control',
                      'admin_control_hint',
                      () => OperatorAdminScreen.open(
                        context,
                        controller.service.register,
                      ),
                    ),
                  (
                    Icons.point_of_sale_outlined,
                    'sell_screen_settings',
                    'sell_screen_settings_hint',
                    () => Get.find<SaleController>().openScreenSettings(),
                  ),
                  if (controller.service.register.operator.value?.role == 'owner')
                    (
                      Icons.lan_outlined,
                      'store_devices',
                      'store_devices_hint',
                      () => openDialog(StoreView(controller.service.register)),
                    ),
                  (
                    Icons.print_outlined,
                    'printer_settings',
                    'printer_settings_hint',
                    () => openDialog(PrinterSetting(controller: controller)),
                  ),
                  (
                    Icons.receipt_long_outlined,
                    'pos_receipt_settings',
                    'pos_receipt_hint',
                    () => openDialog(PosReceiptSetting(controller: controller)),
                  ),
                  (
                    Icons.soup_kitchen_outlined,
                    'kot_settings',
                    'kot_settings_hint',
                    () =>
                        openDialog(KitchenOrderSetting(controller: controller)),
                  ),
                  (
                    Icons.sell_outlined,
                    'label_settings',
                    'label_hint',
                    () =>
                        openDialog(LabelStickerSetting(controller: controller)),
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
                      onTap: open,
                    ),
                  ),
                StationNameCard(database: controller.service.register.database),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
