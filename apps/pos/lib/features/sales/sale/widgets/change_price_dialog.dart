import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/dialog_action_bar.dart';
import '../../../../core/currency_format.dart';
import '../../../../core/pricing.dart';
import '../../../../shared/forms/input_number_dialog_widget.dart';
import '../../../../shared/forms/reusable_reason_field.dart';
import '../cart_line.dart';

typedef PriceChange = ({int amount, String reason, bool remember});

class ChangePriceDialog extends StatefulWidget {
  const ChangePriceDialog({
    super.key,
    required this.line,
    required this.currency,
    required this.reasons,
    required this.forgetReason,
    required this.validAmount,
  });

  final CartLine line;
  final String currency;
  final List<String> reasons;
  final Future<void> Function(String) forgetReason;
  final bool Function(int) validAmount;

  @override
  State<ChangePriceDialog> createState() => _ChangePriceDialogState();
}

class _ChangePriceDialogState extends State<ChangePriceDialog> {
  late int _amount = widget.line.basePrice;
  CartReason _reason = (text: '', remember: false);
  late final _reasons = [...widget.reasons];
  bool _showReason = false;

  @override
  Widget build(BuildContext context) {
    if (!_showReason) {
      final usd = widget.currency == 'USD';
      num major(int amount) => usd ? amount / 100 : amount;
      int minor(num value) => usd ? (value * 100).round() : value.toInt();
      return InputNumberDialogWidget(
        title: 'cart_base_price'.tr,
        useDeviceKeyboardOnMobile: true,
        label: widget.currency,
        value: major(_amount),
        isFloat: usd,
        decimalPlaces: usd ? 2 : 0,
        min: 0,
        max: major(maxPosAmount),
        preset: widget.line.basePriceOverride == null
            ? null
            : (
                label: 'cart_reset_price'.tr,
                value: major(widget.line.catalogBase),
              ),
        validate: (value) => widget.validAmount(minor(value)),
        confirmText: 'next'.tr,
        onConfirm: (value) => setState(() {
          _amount = minor(value);
          _showReason = true;
        }),
      );
    }

    return AlertDialog(
      scrollable: true,
      title: Text('cart_base_price'.tr),
      content: SizedBox(
        width: 304,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(_amount.toMinorCurrency(widget.currency)),
            ReusableReasonField(
              reasons: _reasons,
              initialReason: _reason,
              autofocus: true,
              onChanged: (reason) => setState(() => _reason = reason),
              onForget: (reason) async {
                await widget.forgetReason(reason);
                if (mounted) setState(() => _reasons.remove(reason));
              },
            ),
          ],
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: () => setState(() => _showReason = false),
          child: Text('back'.tr),
        ),
        FilledButton(
          onPressed: _reason.text.isEmpty
              ? null
              : () => Navigator.pop<PriceChange>(context, (
                  amount: _amount,
                  reason: _reason.text,
                  remember: _reason.remember,
                )),
          child: Text('save'.tr),
        ),
      ]),
    );
  }
}
