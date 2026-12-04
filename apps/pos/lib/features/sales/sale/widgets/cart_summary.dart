import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/currency_format.dart';
import '../../../../core/pricing.dart';

class CartSummary extends StatelessWidget {
  const CartSummary({
    super.key,
    required this.amounts,
    required this.taxRule,
    required this.currency,
    required this.needsDiscountReview,
    required this.billDiscount,
    required this.billDiscountAmount,
    this.subtotalLabel,
  });

  final BillTotals amounts;
  final BillDiscount? billDiscount;
  final int billDiscountAmount;
  final Map? taxRule;
  final String currency;
  final bool needsDiscountReview;
  final String? subtotalLabel;

  @override
  Widget build(BuildContext context) {
    final taxes = [amounts.tax1, amounts.tax2, amounts.tax3];
    final discount = amounts.discount - billDiscountAmount;
    num taxRate(int index) => taxRule?['tax_${index + 1}_rate'] as num? ?? 0;
    String taxLabel(int index) {
      final name = (taxRule?['tax_${index + 1}_name'] as String?)?.trim();
      final label = name == null || name.isEmpty ? 'cart_tax_level'.tr : name;
      final rate = taxRate(index);
      return rate > 0 ? '$label ($rate%)' : label;
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 2,
          children: [
            CartAmount(
              label: subtotalLabel ?? 'cart_subtotal'.tr,
              amount: amounts.subtotal.toMinorCurrency(currency),
            ),
            if (discount != 0)
              CartAmount(
                label: 'cart_discount'.tr,
                amount: (-discount).toMinorCurrency(currency),
              ),
            if (billDiscount case final applied?)
              CartAmount(
                label: '${'cart_bill_discount'.tr} · ${applied.note}',
                amount: displayDiscount(
                  -billDiscountAmount,
                  currency,
                  rateBps: applied.bps,
                ),
                amountColor: Theme.of(context).colorScheme.error,
              ),
            for (final (index, tax) in taxes.indexed)
              if (tax != 0 ||
                  (taxRule?['tax_mode'] != 'disabled' && taxRate(index) > 0))
                CartAmount(
                  label: taxLabel(index),
                  amount: tax.toMinorCurrency(currency),
                ),
            if (amounts.rounding != 0)
              CartAmount(
                label: 'split_rounding'.tr,
                amount: amounts.rounding.toMinorCurrency(currency),
              ),
            if (needsDiscountReview)
              Text(
                'cart_tax_discount_review'.tr,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }
}

class CartAmount extends StatelessWidget {
  const CartAmount({
    super.key,
    required this.label,
    required this.amount,
    this.prominent = false,
    this.amountColor,
  });

  final String label;
  final String amount;
  final bool prominent;
  final Color? amountColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = prominent
        ? theme.textTheme.titleLarge?.copyWith(
            fontSize: 23,
            color: theme.colorScheme.primary,
          )
        : theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          );
    return Row(
      spacing: 8,
      children: [
        Expanded(child: Text(label, style: style)),
        if (amount.isNotEmpty)
          Expanded(
            child: Text(
              amount,
              textAlign: TextAlign.end,
              style: style?.copyWith(
                fontWeight: FontWeight.w700,
                color: amountColor,
              ),
            ),
          ),
      ],
    );
  }
}
