import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/dialog_action_bar.dart';
import '../../../../core/currency_format.dart';
import '../../../../core/pricing.dart';
import '../../../../shared/forms/input_number_dialog_widget.dart';
import '../../../../shared/forms/reusable_reason_field.dart';

typedef ItemDiscount = ({int amount, int? bps, CartReason reason});

class ItemDiscountDialog extends StatefulWidget {
  const ItemDiscountDialog({
    super.key,
    required this.currency,
    required this.subtotal,
    required this.reasons,
    required this.forgetReason,
    this.titleKey = 'cart_discount',
    this.initial,
  });

  final String currency;
  final int subtotal;
  final List<String> reasons;
  final Future<void> Function(String) forgetReason;
  final String titleKey;
  final BillDiscount? initial;

  @override
  State<ItemDiscountDialog> createState() => _ItemDiscountDialogState();
}

class _ItemDiscountDialogState extends State<ItemDiscountDialog> {
  late CartReason _reason = (text: widget.initial?.note ?? '', remember: false);
  late final _reasons = [...widget.reasons];
  late bool _percent = widget.initial?.amount == null;
  bool _showNote = false;
  late num? _value = switch (widget.initial) {
    (bps: final int bps, amount: _, note: _) => bps / 100,
    (amount: final int amount, bps: _, note: _) =>
      widget.currency == 'USD' ? amount / 100 : amount,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final decimal = _percent || widget.currency == 'USD';
    final scale = decimal ? 100 : 1;
    if (!_showNote) {
      return InputNumberDialogWidget(
        key: ValueKey(_percent),
        useDeviceKeyboardOnMobile: true,
        title: widget.titleKey.tr,
        header: SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, label: Text('cart_discount_percent'.tr)),
            ButtonSegment(value: false, label: Text('cart_discount_amount'.tr)),
          ],
          selected: {_percent},
          showSelectedIcon: false,
          onSelectionChanged: (selection) => setState(() {
            _percent = selection.single;
            _value = null;
          }),
        ),
        label: _percent ? '%' : widget.currency,
        presets: [
          if (_percent)
            for (var rate = 5; rate <= 50; rate += 5)
              (label: '$rate%', value: rate),
        ],
        value: _value,
        isFloat: decimal,
        decimalPlaces: decimal ? 2 : 0,
        min: 1 / scale,
        max: _percent ? 100 : widget.subtotal.clamp(0, maxPosAmount) / scale,
        footer: widget.initial == null
            ? null
            : TextButton(
                onPressed: () => Navigator.pop<ItemDiscount>(context, (
                  amount: 0,
                  bps: null,
                  reason: (text: '', remember: false),
                )),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                child: Text('cart_remove_bill_discount'.tr),
              ),
        confirmText: 'next'.tr,
        onConfirm: (value) => setState(() {
          _value = value;
          _showNote = true;
        }),
      );
    }

    final units = (_value! * scale).round();
    return AlertDialog(
      scrollable: true,
      title: Text(widget.titleKey.tr),
      content: SizedBox(
        width: 304,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(
              _percent ? '$_value%' : units.toMinorCurrency(widget.currency),
            ),
            ReusableReasonField(
              reasons: _reasons,
              initialReason: _reason,
              label: 'cart_discount_note'.tr,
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
          onPressed: () => setState(() => _showNote = false),
          child: Text('back'.tr),
        ),
        FilledButton(
          onPressed: _reason.text.isEmpty
              ? null
              : () => Navigator.pop<ItemDiscount>(context, (
                  amount: _percent ? 0 : units,
                  bps: _percent ? units : null,
                  reason: _reason,
                )),
          child: Text('save'.tr),
        ),
      ]),
    );
  }
}
