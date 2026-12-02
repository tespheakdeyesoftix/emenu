import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/currency_format.dart';
import '../../../../core/pricing.dart';
import '../../sale_controller.dart';

class CartFooter extends GetView<SaleController> {
  const CartFooter({
    super.key,
    this.onOpenCart,
    this.onOrderFinished,
    this.billActions,
    this.previewTotal,
  });

  final VoidCallback? onOpenCart, onOrderFinished;
  final Widget? billActions;
  final int? previewTotal;

  @override
  Widget build(BuildContext context) => Obx(() {
    final service = controller.service;
    final total = previewTotal ?? service.cartPreviewTotal;
    final quantity = normalizedQuantity(
      service.cart.fold<num>(0, (sum, line) => sum + line.quantity),
    );
    final currency = service.currency;
    final secondaryCurrency = currency == 'USD' ? 'KHR' : 'USD';
    final rate = service.exchangeRate;
    String? secondary;
    String? rateLabel;
    try {
      secondary = (primaryToSecondary(
        total,
        currency,
        rate,
      )).toMinorCurrency(secondaryCurrency);
      final value = double.parse(rate);
      if (value.isFinite && value > 0) {
        rateLabel =
            '1 $currency = ${formatExchangeRate(value)} $secondaryCurrency';
      }
    } on FormatException {
      // Keep the primary amount available if the alternate currency is invalid.
    }
    Future<void> checkout({required bool pay}) async {
      if (pay) {
        await controller.pay(context, total, onCompleted: onOrderFinished);
        return;
      }
      final generation = service.billGeneration;
      await controller.submitOrder(context);
      if (context.mounted && generation != service.billGeneration) {
        onOrderFinished?.call();
      }
    }

    final colors = Theme.of(context).colorScheme;
    final inSheet = billActions != null;
    final lastAdded = onOpenCart == null ? null : service.lastAddedLine;
    final totals = _CartTotals(
      total: total.toMinorCurrency(currency),
      secondary: secondary,
      quantity: quantity,
      rateLabel: rateLabel,
      compact: inSheet,
      lastItem: lastAdded == null
          ? null
          : (
              name: lastAdded.name(
                controller.screenSettings.languageCode(
                  Get.locale?.languageCode ?? 'km',
                ),
              ),
              quantity: normalizedQuantity(lastAdded.quantity),
            ),
    );
    return Material(
      color: inSheet ? Colors.black : colors.primary,
      borderRadius: BorderRadius.circular(inSheet ? 12 : 16),
      clipBehavior: Clip.antiAlias,
      elevation: onOpenCart == null ? 0 : 4,
      child: onOpenCart != null
          ? InkWell(
              onTap: onOpenCart,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(child: totals),
                    const SizedBox(width: 8),
                    Icon(Icons.expand_less, color: colors.onPrimary),
                  ],
                ),
              ),
            )
          : Padding(
              padding: inSheet
                  ? const EdgeInsets.fromLTRB(10, 0, 10, 4)
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: inSheet ? 2 : 8,
                children: [
                  if (billActions != null) ...[
                    billActions!,
                    Divider(
                      height: 1,
                      color: colors.onPrimary.withValues(alpha: .2),
                    ),
                  ],
                  totals,
                  _CartCheckoutActions(
                    showPayment: !service.mobileOrderMode,
                    compact: inSheet,
                    onPay: service.canStartPayment
                        ? () => checkout(pay: true)
                        : null,
                    onSubmit: service.canStartSubmit
                        ? () => checkout(pay: false)
                        : null,
                  ),
                ],
              ),
            ),
    );
  });
}

class _CartTotals extends StatelessWidget {
  const _CartTotals({
    required this.total,
    required this.secondary,
    required this.quantity,
    required this.rateLabel,
    required this.compact,
    this.lastItem,
  });

  final String total;
  final String? secondary;
  final num quantity;
  final String? rateLabel;
  final bool compact;
  final ({String name, num quantity})? lastItem;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = theme.colorScheme.onPrimary;
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: foreground.withValues(alpha: .78),
      height: compact ? 1.3 : 1.4,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: compact ? 8 : 12,
      children: [
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: compact ? 0 : 2,
            children: [
              Text(
                'total'.tr,
                style:
                    (compact
                            ? theme.textTheme.titleSmall
                            : theme.textTheme.titleMedium)
                        ?.copyWith(
                          color: foreground,
                          fontWeight: FontWeight.w700,
                        ),
              ),
              if (lastItem case final item?)
                Row(
                  spacing: 4,
                  children: [
                    Flexible(
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: foreground,
                        ),
                      ),
                    ),
                    Text(
                      '× ${item.quantity}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ],
                ),
              Wrap(
                spacing: compact ? 6 : 10,
                children: [
                  Text(
                    '${'cart_total_quantity'.tr} · $quantity',
                    style: secondaryStyle,
                  ),
                  if (rateLabel != null)
                    Text(rateLabel!, style: secondaryStyle),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: compact ? 0 : 2,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  total,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: compact ? 22 : 26,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ),
              if (secondary != null)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(secondary!, style: secondaryStyle),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CartCheckoutActions extends StatelessWidget {
  const _CartCheckoutActions({
    this.onPay,
    this.onSubmit,
    required this.compact,
    this.showPayment = true,
  });

  final VoidCallback? onPay, onSubmit;
  final bool compact;
  final bool showPayment;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = colors.onPrimary;
    ButtonStyle actionStyle({required bool primary}) => FilledButton.styleFrom(
      foregroundColor: primary ? colors.primary : ink,
      backgroundColor: primary ? ink : ink.withValues(alpha: .14),
      side: primary
          ? null
          : BorderSide(
              color: ink.withValues(alpha: onSubmit == null ? .12 : .38),
            ),
      disabledForegroundColor: ink.withValues(alpha: .48),
      disabledBackgroundColor: ink.withValues(alpha: .08),
      minimumSize: Size(48, compact ? 40 : 48),
      tapTargetSize: compact ? MaterialTapTargetSize.padded : null,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 14,
        vertical: compact ? 6 : 12,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(compact ? 10 : 12),
      ),
    );
    return Row(
      spacing: 8,
      children: [
        if (showPayment)
        Expanded(
          child: FilledButton.icon(
            style: actionStyle(primary: true),
            onPressed: onPay,
            icon: const Icon(Icons.payments_outlined, size: 20),
            label: Text('pay'.tr),
          ),
        ),
        Expanded(
          child: FilledButton.tonalIcon(
            style: actionStyle(primary: false),
            onPressed: onSubmit,
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text('cart_submit'.tr),
          ),
        ),
      ],
    );
  }
}
