import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../settings/setting_controller.dart';
import '../../../settings/widgets/printer_setting.dart';

import '../../sale_controller.dart';
import '../sale_service.dart';
import 'view_temp_bill_dialog_widget.dart';

class DesktopSaleActionWidget extends GetView<SaleController> {
  const DesktopSaleActionWidget({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: LayoutBuilder(
          builder: (context, box) {
            final showLabels =
                box.maxWidth >= 420 &&
                MediaQuery.textScalerOf(context).scale(11) <= 14;
            return Semantics(
              container: true,
              label: 'cart_order_actions'.tr,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.inverseSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: colors.onInverseSurface.withValues(alpha: .18),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colors.shadow.withValues(alpha: .28),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Row(
                    spacing: 4,
                    children: [
                      Expanded(
                        child: Obx(() {
                          final service = controller.service;
                          final cancelling = service.billRequested;
                          return _DockActionButton(
                            showLabel: showLabels,
                            label: (cancelling
                                    ? 'cancel_print_short'
                                    : 'sale_print_bill')
                                .tr,
                            tooltip: cancelling ? 'cancel_print_bill'.tr : null,
                            icon: Icons.print_outlined,
                            destructive: cancelling,
                            onPressed: cancelling
                                ? () => controller.cancelPrintBill(context)
                                : (service.canSubmit ? service.printBill : null),
                          );
                        }),
                      ),
                      Expanded(
                        child: Obx(
                          () => _DockActionButton(
                            showLabel: showLabels,
                            label: 'cart_discount'.tr,
                            icon: Icons.percent_rounded,
                            onPressed: controller.service.canEditBillDiscount
                                ? () => controller.editBillDiscount(context)
                                : null,
                          ),
                        ),
                      ),
                      const _DockDivider(),
                      Expanded(
                        flex: showLabels ? 3 : 2,
                        child: Row(
                          spacing: 4,
                          children: [
                            Expanded(
                              child: Obx(() {
                                final service = controller.service;
                                return _DockActionButton(
                                  showLabel: showLabels,
                                  label: 'sale_new_order'.tr,
                                  icon: Icons.add_task_rounded,
                                  background: colors.onInverseSurface,
                                  foreground: colors.inverseSurface,
                                  onPressed: service.billRequested ||
                                          service.canSubmitAndNew
                                      ? () => controller.submitOrder(
                                          context,
                                          startNew: true,
                                        )
                                      : null,
                                );
                              }),
                            ),
                            Expanded(
                              child: Obx(() {
                                final service = controller.service;
                                return _DockActionButton(
                                  showLabel: showLabels,
                                  label: 'sale_quick_pay'.tr,
                                  icon: Icons.bolt_rounded,
                                  background: colors.onInverseSurface
                                      .withValues(alpha: .16),
                                  onPressed: service.canStartPayment
                                      ? () => controller.quickPay(context)
                                      : null,
                                );
                              }),
                            ),
                          ],
                        ),
                      ),
                      const _DockDivider(),
                      Expanded(child: _DockMoreMenu(showLabel: showLabels)),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// Deliberately leaves orders, payments, printing and register state untouched.
void _previewAction() {}

class _DockActionButton extends StatelessWidget {
  const _DockActionButton({
    required this.label,
    required this.icon,
    this.background,
    this.foreground,
    required this.onPressed,
    this.showLabel = true,
    this.tooltip,
    this.destructive = false,
  });

  final String label;
  final String? tooltip;
  final IconData icon;
  final Color? background;
  final Color? foreground;
  final VoidCallback? onPressed;
  final bool showLabel;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ink =
        destructive ? colors.onError : foreground ?? colors.onInverseSurface;
    final disabledInk = destructive
        ? colors.onErrorContainer.withValues(alpha: .65)
        : colors.onInverseSurface.withValues(alpha: .55);
    return Tooltip(
      message: tooltip ?? label,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: ink,
          backgroundColor: destructive ? colors.error : background,
          iconColor: ink,
          disabledForegroundColor: disabledInk,
          disabledIconColor: disabledInk,
          disabledBackgroundColor: destructive
              ? colors.errorContainer
              : colors.onInverseSurface.withValues(alpha: .08),
          minimumSize: Size(44, showLabel ? 52 : 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: theme.textTheme.labelMedium?.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18),
            if (showLabel) ...[
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label, maxLines: 1, softWrap: false),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DockDivider extends StatelessWidget {
  const _DockDivider();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 24,
    child: VerticalDivider(
      width: 1,
      thickness: 1,
      color: Theme.of(
        context,
      ).colorScheme.onInverseSurface.withValues(alpha: .25),
    ),
  );
}

class _DockMoreMenu extends GetView<SaleController> {
  const _DockMoreMenu({required this.showLabel});

  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) => MenuAnchor(
        // Align the popup's right edge with More. At the bottom of the screen,
        // Material positions it above the dock and keeps it inside the viewport.
        alignmentOffset: Offset(box.maxWidth - 304, 10),
        crossAxisUnconstrained: false,
        consumeOutsideTap: true,
        style: MenuStyle(
          alignment: AlignmentDirectional.bottomStart,
          backgroundColor: WidgetStatePropertyAll(colors.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(6),
          shadowColor: WidgetStatePropertyAll(
            colors.shadow.withValues(alpha: .10),
          ),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
          minimumSize: const WidgetStatePropertyAll(Size(304, 0)),
          maximumSize: const WidgetStatePropertyAll(Size(304, double.infinity)),
          side: WidgetStatePropertyAll(
            BorderSide(color: colors.outlineVariant),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
        ),
        builder: (context, menu, child) => _DockActionButton(
          showLabel: showLabel,
          label: 'cart_more'.tr,
          icon: Icons.more_horiz_rounded,
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        ),
        menuChildren: [
          Obx(() => controller.service.billRequested ? _MoreMenuItem(
            label: 'receipt_reprint_bill',
            icon: Icons.print_outlined,
            onPressed: controller.service.reprintRequestedBill,
          ) : const SizedBox.shrink()),
          _MoreMenuItem(
            label: 'receipt_printer',
            icon: Icons.print_outlined,
            onPressed: () async {
              try { await showDialog<void>(context: context, builder: (_) =>
                PrinterSetting(controller: Get.find<SettingController>())); }
              catch (error) { controller.service.register.showError(error); }
            },
          ),
          _MoreMenuItem(
            label: 'sale_view_bill',
            icon: Icons.receipt_long_outlined,
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) =>
                  ViewTempBillDialogWidget(service: controller.service),
            ),
          ),
          Obx(
            () => controller.service.canSwitchCatalogMenu
                ? _MoreMenuItem(
                    label: 'sale_change_menu',
                    icon: Icons.swap_horiz_rounded,
                    onPressed: () => controller.switchMenu(context),
                  )
                : const SizedBox.shrink(),
          ),
          Obx(
            () => _MoreMenuItem(
              label: 'sale_change_merge_table',
              icon: Icons.table_restaurant_outlined,
              onPressed: controller.service.canOpenTable
                  ? () => controller.changeMergeTable(context)
                  : null,
            ),
          ),
          Obx(
            () => _MoreMenuItem(
              label: 'split_bill',
              icon: Icons.call_split_rounded,
              onPressed: controller.service.canOpenBillSplit
                  ? () => controller.splitBill(context)
                  : null,
            ),
          ),
          Obx(
            () => _MoreMenuItem(
              label: 'sale_change_price_list_rule',
              icon: Icons.price_change_outlined,
              onPressed: controller.service.canSwitchPriceListRule
                  ? () => controller.switchPriceList(context)
                  : null,
            ),
          ),
          Obx(
            () => _MoreMenuItem(
              label: 'sale_note',
              icon: Icons.edit_note_rounded,
              onPressed: controller.service.cartEditable &&
                      controller.service.supportsSaleNotes
                  ? () => controller.editSaleNote(context)
                  : null,
            ),
          ),
          Obx(
            () => _MoreMenuItem(
              label: 'sale_change_tax_rule',
              icon: Icons.receipt_outlined,
              onPressed: controller.service.canChangeTaxRule
                  ? () => controller.changeTaxRule(context)
                  : null,
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Divider(height: 1),
          ),
          Obx(
            () => _MoreMenuItem(
              label: 'sale_void_bill',
              icon: Icons.block_rounded,
              destructive: true,
              onPressed: controller.service.canVoidBills &&
                      controller.service.activeHeldBill != null
                  ? () => controller.voidActiveBill(context)
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreMenuItem extends StatelessWidget {
  const _MoreMenuItem({
    required this.label,
    required this.icon,
    this.destructive = false,
    this.onPressed = _previewAction,
  });

  final String label;
  final IconData icon;
  final bool destructive;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = destructive ? colors.error : colors.onSurface;
    return MenuItemButton(
      onPressed: onPressed,
      leadingIcon: Icon(
        icon,
        size: 20,
        color: destructive ? color : colors.onSurfaceVariant,
      ),
      style: MenuItemButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(label.tr),
    );
  }
}
