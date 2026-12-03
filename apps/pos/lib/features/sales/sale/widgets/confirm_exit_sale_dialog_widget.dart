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

  static const _buttonStyle = ButtonStyle(
    alignment: AlignmentDirectional.centerStart,
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
  );

  Widget _label(String title, String description) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      Text(title.tr),
      Text(
        description.tr,
        style: const TextStyle(fontWeight: FontWeight.normal),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text((switchingBill ? 'switch_bill_title' : 'exit_sale_title').tr),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (switchingBill) Text('switch_bill_message'.tr),
          OutlinedButton(
            style: _buttonStyle,
            onPressed: () => Navigator.pop(context, SaleExitChoice.hold),
            child: _label('exit_hold_order', 'exit_hold_description'),
          ),
          FilledButton(
            style: _buttonStyle,
            onPressed: canSubmit
                ? () => Navigator.pop(context, SaleExitChoice.submit)
                : null,
            child: _label('exit_submit_order', 'exit_submit_description'),
          ),
          OutlinedButton(
            style: _buttonStyle,
            onPressed: () => Navigator.pop(
              context,
              switchingBill ? null : SaleExitChoice.continueWithoutSaving,
            ),
            child: _label(
              switchingBill ? 'cancel' : 'exit_continue',
              switchingBill
                  ? 'switch_bill_cancel_description'
                  : 'exit_sale_message',
            ),
          ),
        ],
      ),
    ),
  );
}
