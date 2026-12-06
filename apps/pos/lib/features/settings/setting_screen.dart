import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../ui/store_device_dialog.dart';
import '../../core/telegram_notifications.dart';
import '../../ui/local_transaction_reset_dialog.dart';
import '../../shared/detail_dialog.dart';
import '../../shared/app_version_label.dart';
import '../sales/sale_controller.dart';
import 'operator_admin_screen.dart';
import 'setting_controller.dart';
import 'theme_settings.dart';
import 'widgets/printer_setting.dart';
import 'widgets/pos_receipt_setting.dart';
import 'widgets/kitchen_order_setting.dart';
import 'widgets/label_sticker_setting.dart';
import 'widgets/station_name_card.dart';
import 'widgets/check_for_update_widget.dart';
import 'widgets/device_mode_card.dart';
import 'widgets/currency_rounding_card.dart';
import 'widgets/exchange_rate_card.dart';
import 'widgets/working_day_and_shift_report_setting.dart';
import '../customer_display/widgets/customer_display_setting.dart';
import 'widgets/settings_row.dart';
import 'widgets/telegram_notification_setting.dart';
import 'widgets/theme_setting_dialog_widget.dart';

class SettingScreen extends GetView<SettingController> {
  const SettingScreen({super.key});

  @override
  Widget build(BuildContext context) => Obx(() {
    final register = controller.service.register;
    if (!register.canAccessSettings) return const SizedBox.shrink();
    final profileContext = register.snapshot.value?['context'];
    final telegram = PosTelegramSettings.fromContext(profileContext);

    SettingsRow setting(
      IconData icon,
      String title,
      String hint,
      VoidCallback open,
    ) => SettingsRow(
      icon: icon,
      title: title.tr,
      description: hint.tr,
      onTap: open,
    );

    final device = _SettingsGroup('settings_this_register'.tr, [
      DeviceModeCard(register: register),
      StationNameCard(database: register.database),
      if (!kIsWeb && Theme.of(context).platform == TargetPlatform.android)
        CheckForUpdateWidget(apiOrigin: register.installation.value?.apiOrigin),
      setting(
        Icons.palette_outlined,
        'theme_settings',
        'theme_settings_hint',
        () => showResponsiveDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ThemeSettingDialogWidget(
            settings: Get.find<ThemeSettings>(),
          ),
        ),
      ),
      if (register.posFeatureEnabled('customer_display'))
        setting(
          Icons.connected_tv_outlined,
          'cd_title',
          'cd_settings_hint',
          () => showDetailDialog(context, (_) => const CustomerDisplaySetting()),
        ),
    ]);
    final sales = _SettingsGroup('settings_sales_payments'.tr, [
      setting(
        Icons.point_of_sale_outlined,
        'sell_screen_settings',
        'sell_screen_settings_hint',
        () => Get.find<SaleController>().openScreenSettings(),
      ),
      ExchangeRateCard(register: register),
      CurrencyRoundingCard(register: register),
    ]);
    final network = _SettingsGroup('settings_store_network'.tr, [
      if (telegram.events.isNotEmpty && register.installation.value != null)
        TelegramNotificationSetting(register: register),
      setting(
        Icons.dns_outlined,
        'offline_pos_server',
        'offline_pos_server_hint',
        () => showDetailDialog(
          context,
          (_) => StoreDeviceDialog.server(register),
        ),
      ),
      setting(
        Icons.lan_outlined,
        'store_client',
        'store_client_hint',
        () => showDetailDialog(
          context,
          (_) => StoreDeviceDialog.client(register),
        ),
      ),
    ]);
    final printing = _SettingsGroup('settings_printing_reports'.tr, [
      setting(
        Icons.print_outlined,
        'printer_settings',
        'printer_settings_hint',
        () => showDetailDialog(
          context,
          (_) => PrinterSetting(controller: controller),
        ),
      ),
      setting(
        Icons.receipt_long_outlined,
        'pos_receipt_settings',
        'pos_receipt_hint',
        () => showDetailDialog(
          context,
          (_) => PosReceiptSetting(controller: controller),
        ),
      ),
      setting(
        Icons.soup_kitchen_outlined,
        'kot_settings',
        'kot_settings_hint',
        () => showDetailDialog(
          context,
          (_) => KitchenOrderSetting(controller: controller),
        ),
      ),
      setting(
        Icons.sell_outlined,
        'label_settings',
        'label_hint',
        () => showDetailDialog(
          context,
          (_) => LabelStickerSetting(controller: controller),
        ),
      ),
      setting(
        Icons.summarize_outlined,
        'report_settings',
        'report_settings_hint',
        () => showDetailDialog(
          context,
          (_) => WorkingDayAndShiftReportSetting(register: register),
        ),
      ),
    ]);
    final administration = [
      if (OperatorAdminScreen.canOpen(register))
        setting(
          Icons.admin_panel_settings_outlined,
          'admin_control',
          'admin_control_hint',
          () => OperatorAdminScreen.open(context, register),
        ),
      if (!register.paired.value)
        SettingsRow(
          icon: Icons.delete_outline,
          title: 'local_reset_title'.tr,
          description: 'local_reset_hint'.tr,
          destructive: true,
          onTap: () => showLocalTransactionReset(context, register),
        ),
    ];

    final first = [device, sales, network];
    final second = [
      printing,
      if (administration.isNotEmpty)
        _SettingsGroup('settings_administration'.tr, administration),
    ];
    Widget column(List<Widget> groups) => Column(
      spacing: 20,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: groups,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.maxWidth >=
            900 * (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1, 2);
        return SingleChildScrollView(
          padding: EdgeInsets.all(constraints.maxWidth < 600 ? 16 : 24),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 1120 : 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 24,
                      children: [
                        Expanded(child: column(first)),
                        Expanded(child: column(second)),
                      ],
                    )
                  else
                    column([...first, ...second]),
                  const Padding(
                    padding: EdgeInsets.only(top: 24),
                    child: AppVersionLabel(),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  });
}

class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup(this.label, this.rows);
  final String label;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 4),
        child: Semantics(
          header: true,
          child: Text(
            label,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 64),
              rows[i],
            ],
          ],
        ),
      ),
    ],
  );
}
