import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/seating_labels.dart';
import '../../sale_controller.dart';
import '../sale_service.dart';
import 'view_temp_bill_dialog_widget.dart';
import '../../../../shared/detail_dialog.dart';

class DesktopSaleActionWidget extends GetView<SaleController> {
  const DesktopSaleActionWidget({
    super.key,
    this.iconOnly = false,
    this.onOrderFinished,
    this.onNewOrderStarted,
  });

  final bool iconOnly;
  final VoidCallback? onOrderFinished;
  final VoidCallback? onNewOrderStarted;

  @override
  Widget build(BuildContext context) => Obx(() {
    final service = controller.service;
    final colors = Theme.of(context).colorScheme;
    VoidCallback? billAction(Future<void> Function()? action) {
      if (action == null || onOrderFinished == null) return action;
      return () async {
        final generation = service.billGeneration;
        await action();
        if (context.mounted &&
            generation != service.billGeneration &&
            ModalRoute.of(context)?.isCurrent == true) {
          onOrderFinished?.call();
        }
      };
    }

    final more = [
      if (service.billRequested)
        _Action(
          'receipt_reprint_bill',
          Icons.print_outlined,
          service.reprintRequestedBill,
        ),
      _Action(
        'sale_view_bill',
        Icons.receipt_long_outlined,
        () => showDetailDialog(
          context,
          (_) => ViewTempBillDialogWidget(service: service),
        ),
      ),
      if (service.canSwitchCatalogMenu)
        _Action(
          'sale_change_menu',
          Icons.swap_horiz_rounded,
          () => controller.switchMenu(context),
        ),
      if (service.saleTypes.supported)
        _Action(
          'change_sale_type',
          Icons.sell_outlined,
          service.cartEditable
              ? () => controller.changeSaleType(context)
              : null,
        ),
      if (service.saleType == 'delivery' &&
          service.saleTypes.allows('delivery'))
        _Action(
          'change_delivery_company',
          Icons.delivery_dining,
          service.cartEditable
              ? () => controller.changeDeliveryCompany(context)
              : null,
        ),
      _Action(
        'sale_change_merge_table',
        Icons.table_restaurant_outlined,
        billAction(
          service.canOpenTable
              ? () => controller.changeMergeTable(context)
              : null,
        ),
      ),
      _Action(
        'split_bill',
        Icons.call_split_rounded,
        billAction(
          service.canOpenBillSplit ? () => controller.splitBill(context) : null,
        ),
      ),
      _Action(
        'sale_change_price_list_rule',
        Icons.price_change_outlined,
        service.canSwitchPriceListRule
            ? () => controller.switchPriceList(context)
            : null,
      ),
      _Action(
        'reprint_kot',
        Icons.print_outlined,
        service.canReprintSubmittedKOT
            ? () => controller.reprintKOT(context)
            : null,
      ),
      _Action(
        'sale_note',
        Icons.edit_note_rounded,
        service.cartEditable && service.supportsSaleNotes
            ? () => controller.editSaleNote(context)
            : null,
      ),
      _Action(
        'sale_change_tax_rule',
        Icons.receipt_outlined,
        service.canChangeTaxRule
            ? () => controller.changeTaxRule(context)
            : null,
      ),
      if (!service.mobileOrderMode) _Action(
        'sale_void_bill',
        Icons.block_rounded,
        billAction(
          service.canVoidBills && service.activeHeldBill != null
              ? () => controller.voidActiveBill(context)
              : null,
        ),
        destructive: true,
      ),
    ];
    final pins = service.pinnedDockActions.toList();
    final pinned = [
      for (final id in pins)
        for (final action in more)
          if (action.label == id) action,
    ];
    final cancelling = service.billRequested;
    // Read cart-dependent state in Obx; LayoutBuilder runs later during layout.
    final canPrint = service.canSubmit;
    final canDiscount = service.canEditBillDiscount;
    final canStartNew = cancelling || service.canSubmitAndNew;
    final canQuickPay = service.canStartPayment;
    final showPayment = !service.mobileOrderMode;
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 520.0 + 88 * pinned.length),
        child: LayoutBuilder(
          builder: (context, box) {
            final labels =
                !iconOnly &&
                box.maxWidth >= 420 &&
                MediaQuery.textScalerOf(context).scale(11) <= 14;
            final actions = [
              _DockActionButton(
                inline: iconOnly,
                showLabel: labels,
                label:
                    (cancelling ? 'cancel_print_short' : 'sale_print_bill').tr,
                tooltip: cancelling ? 'cancel_print_bill'.tr : null,
                icon: Icons.print_outlined,
                destructive: cancelling,
                onPressed: billAction(
                  cancelling
                      ? () => controller.cancelPrintBill(context)
                      : canPrint
                      ? service.printBill
                      : null,
                ),
              ),
              _DockActionButton(
                inline: iconOnly,
                showLabel: labels,
                label: 'cart_discount'.tr,
                icon: Icons.percent_rounded,
                onPressed: canDiscount
                    ? () => controller.editBillDiscount(context)
                    : null,
              ),
              _DockActionButton(
                inline: iconOnly,
                showLabel: labels,
                label: 'sale_new_order'.tr,
                icon: Icons.add_task_rounded,
                background: colors.onInverseSurface,
                foreground: colors.inverseSurface,
                onPressed: canStartNew
                    ? () async {
                        final started = await controller.submitOrder(
                          context,
                          startNew: true,
                        );
                        if (started &&
                            context.mounted &&
                            ModalRoute.of(context)?.isCurrent == true) {
                          onNewOrderStarted?.call();
                        }
                      }
                    : null,
              ),
              if (showPayment) _DockActionButton(
                inline: iconOnly,
                showLabel: labels,
                label: 'sale_quick_pay'.tr,
                icon: Icons.bolt_rounded,
                background: colors.onInverseSurface.withValues(alpha: .16),
                onPressed: canQuickPay
                    ? () => controller.quickPay(
                        context,
                        onCompleted: onOrderFinished,
                      )
                    : null,
              ),
              for (final action in pinned)
                _DockActionButton(
                  inline: iconOnly,
                  showLabel: labels,
                  label: context.seatingText(action.label),
                  icon: action.icon,
                  destructive: action.destructive,
                  onPressed: action.onPressed,
                ),
            ];
            return Semantics(
              container: true,
              label: 'cart_order_actions'.tr,
              child: DecoratedBox(
                decoration: iconOnly
                    ? const BoxDecoration()
                    : BoxDecoration(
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
                  padding: iconOnly ? EdgeInsets.zero : const EdgeInsets.all(6),
                  child: Row(
                    spacing: 4,
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, space) {
                            final width = space.maxWidth.clamp(
                              actions.length * (labels ? 76.0 : 48.0) +
                                  (iconOnly ? (actions.length - 1) * 4 : 0),
                              double.infinity,
                            );
                            return SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(
                                width: width,
                                child: Row(
                                  spacing: 4,
                                  children: [
                                    for (final button in actions)
                                      Expanded(child: button),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      SizedBox(
                        width: labels ? 78 : 48,
                        child: _DockMoreMenu(
                          showLabel: labels,
                          actions: more,
                          inline: iconOnly,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  });
}

class _Action {
  const _Action(
    this.label,
    this.icon,
    this.onPressed, {
    this.destructive = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool destructive;
}

class _DockActionButton extends StatelessWidget {
  const _DockActionButton({
    this.inline = false,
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
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (inline) {
      return IconButton(
        onPressed: onPressed,
        tooltip: tooltip ?? label,
        icon: Icon(icon, size: 18),
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: destructive ? Colors.red.shade200 : colors.onPrimary,
          disabledForegroundColor: colors.onPrimary.withValues(alpha: .42),
        ),
      );
    }
    final ink = destructive
        ? colors.onError
        : foreground ?? colors.onInverseSurface;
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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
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
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DockMoreMenu extends GetView<SaleController> {
  const _DockMoreMenu({
    required this.showLabel,
    required this.actions,
    required this.inline,
  });
  final bool showLabel;
  final bool inline;
  final List<_Action> actions;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = colors.onInverseSurface;
    final muted = ink.withValues(alpha: .50);
    final divider = ink.withValues(alpha: .24);
    final destructiveInk = colors.brightness == Brightness.light
        ? Colors.red.shade200
        : Colors.red.shade900;
    ButtonStyle actionStyle(_Action action) {
      final foreground = action.destructive ? destructiveInk : ink;
      return MenuItemButton.styleFrom(
        foregroundColor: foreground,
        iconColor: foreground,
        disabledForegroundColor: muted,
        disabledIconColor: muted,
        overlayColor: foreground,
      );
    }

    return LayoutBuilder(
      builder: (context, box) => MenuAnchor(
        // Align the popup's right edge with More. At the bottom of the screen,
        // Material positions it above the dock and keeps it inside the viewport.
        alignmentOffset: Offset(box.maxWidth - 304, 10),
        crossAxisUnconstrained: false,
        consumeOutsideTap: true,
        style: MenuStyle(
          alignment: AlignmentDirectional.bottomStart,
          backgroundColor: WidgetStatePropertyAll(colors.inverseSurface),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(6),
          shadowColor: WidgetStatePropertyAll(
            colors.shadow.withValues(alpha: .10),
          ),
          padding: const WidgetStatePropertyAll(EdgeInsets.all(8)),
          minimumSize: const WidgetStatePropertyAll(Size(304, 0)),
          maximumSize: const WidgetStatePropertyAll(Size(304, double.infinity)),
          side: WidgetStatePropertyAll(BorderSide(color: divider)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
        ),
        builder: (context, menu, child) => _DockActionButton(
          inline: inline,
          showLabel: showLabel,
          label: 'cart_more'.tr,
          icon: Icons.more_horiz_rounded,
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        ),
        menuChildren: [
          for (final action in actions) ...[
            if (action.destructive) Divider(height: 1, color: divider),
            SizedBox(
              width: 288,
              child: Row(
                children: [
                  Expanded(
                    child: MenuItemButton(
                      onPressed: action.onPressed,
                      leadingIcon: Icon(action.icon, size: 20),
                      style: actionStyle(action),
                      child: Text(context.seatingText(action.label)),
                    ),
                  ),
                  Obx(() {
                    final service = controller.service;
                    final pinned = service.pinnedDockActions.contains(
                      action.label,
                    );
                    final full =
                        service.pinnedDockActions.length >=
                        SaleService.maxDockPins;
                    return IconButton(
                      key: ValueKey('pin-${action.label}'),
                      style: IconButton.styleFrom(
                        foregroundColor: ink,
                        disabledForegroundColor: muted,
                        hoverColor: ink.withValues(alpha: .08),
                        focusColor: ink.withValues(alpha: .12),
                      ),
                      tooltip:
                          (pinned
                                  ? 'unpin_dock'
                                  : full
                                  ? 'dock_pin_limit'
                                  : 'pin_dock')
                              .tr,
                      icon: Icon(
                        pinned ? Icons.push_pin : Icons.push_pin_outlined,
                      ),
                      onPressed: !pinned && full
                          ? null
                          : () => service.toggleDockPin(action.label),
                    );
                  }),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
