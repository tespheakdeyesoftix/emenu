import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/dialog_action_bar.dart';
import '../../../printing/receipt_template_picker.dart';
import '../../../printing/templates/pos_receipt.dart';

class QuickPayDialog extends StatelessWidget {
  const QuickPayDialog({
    super.key,
    required this.amount,
    this.method,
    this.rounding,
    required this.templates,
    required this.selected,
    required this.onTemplateChanged,
  });
  final String amount;
  final String? method, rounding;
  final List<PosReceiptSettings> templates;
  final PosReceiptSettings selected;
  final ValueChanged<PosReceiptSettings> onTemplateChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      title: Text('sale_quick_pay'.tr),
      content: SizedBox(
        width: 392,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      'payment_amount_due'.tr,
                      style: theme.textTheme.bodySmall,
                    ),
                    Text(
                      amount,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (method != null) Text(method!),
                    if (rounding != null)
                      Text("${'currency_rounding'.tr}: $rounding"),
                  ],
                ),
              ),
            ),
            if (templates.length > 1)
              ReceiptTemplatePicker(
                templates: templates,
                initialSelection: selected,
                onChanged: onTemplateChanged,
              ),
          ],
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('cancel'.tr),
        ),
        OutlinedButton.icon(
          onPressed: () => Navigator.pop(context, false),
          icon: const Icon(Icons.payments_outlined),
          label: Text('payment_pay_without_print'.tr),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.print_outlined),
          label: Text('payment_pay_and_print'.tr),
        ),
      ], reverseWhenStacked: true),
    );
  }
}
