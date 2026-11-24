import 'package:flutter/material.dart';
import 'package:get/get.dart';

enum SaleExitChoice { hold, submit, continueWithoutSaving }

class ConfirmExitSaleDialogWidget extends StatelessWidget {
  const ConfirmExitSaleDialogWidget({
    super.key,
    required this.canSubmit,
    this.switchingBill = false,
  });

  final bool canSubmit;
  final bool switchingBill;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text((switchingBill ? 'switch_bill_title' : 'exit_sale_title').tr),
    content: Text(
      (switchingBill ? 'switch_bill_message' : 'exit_sale_message').tr,
    ),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context, SaleExitChoice.hold),
        child: Text('exit_hold_order'.tr),
      ),
      FilledButton(
        onPressed: canSubmit
            ? () => Navigator.pop(context, SaleExitChoice.submit)
            : null,
        child: Text('exit_submit_order'.tr),
      ),
      TextButton(
        onPressed: () => Navigator.pop(
          context,
          switchingBill ? null : SaleExitChoice.continueWithoutSaving,
        ),
        child: Text((switchingBill ? 'cancel' : 'exit_continue').tr),
      ),
    ],
  );
}
