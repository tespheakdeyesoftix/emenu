import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../shared/dialog_action_bar.dart';
import '../../../../core/pricing.dart';
import '../../../../core/register_database.dart';
import '../../../../shared/forms/input_number_dialog_widget.dart';
import '../cart_line.dart';

typedef ItemDeletion = ({num quantity, String reason, bool remember});

class DeleteCartItemDialog extends StatefulWidget {
  const DeleteCartItemDialog({
    super.key,
    required this.line,
    required this.reasons,
    required this.database,
  });

  final CartLine line;
  final List<String> reasons;
  final RegisterDatabase database;

  @override
  State<DeleteCartItemDialog> createState() => _DeleteCartItemDialogState();
}

class _DeleteCartItemDialogState extends State<DeleteCartItemDialog> {
  final reason = TextEditingController();
  late num quantity = widget.line.quantity < 1 ? widget.line.quantity : 1;
  late final saved = [...widget.reasons];
  bool showReason = false;
  bool remember = false;
  bool removing = false;
  String? error;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> forget(String value) async {
    setState(() {
      removing = true;
      error = null;
    });
    try {
      await widget.database.forgetDeletionReason(value);
      if (mounted) {
        setState(() {
          saved.remove(value);
          remember = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'LOCAL_ERROR'.tr);
    } finally {
      if (mounted) setState(() => removing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = 'cart_delete_item'.tr;
    final quantityLabel = 'cart_delete_qty'.tr;
    final name = widget.line.name(Get.locale?.languageCode ?? 'km');
    if (!showReason) {
      return InputNumberDialogWidget(
        title: title,
        header: Column(
          spacing: 4,
          children: [
            Text(name, textAlign: TextAlign.center),
            Text(
              'cart_delete_range'.trParams({'max': '${widget.line.quantity}'}),
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
          ],
        ),
        label: quantityLabel,
        value: quantity,
        isFloat: true,
        decimalPlaces: 3,
        min: 0.001,
        max: widget.line.quantity,
        validate: validSaleQuantity,
        confirmText: 'next'.tr,
        onConfirm: (value) => setState(() {
          quantity = normalizedQuantity(value);
          showReason = true;
        }),
      );
    }

    final value = reason.text.trim();
    final alreadySaved = saved.any(
      (s) => s.toLowerCase() == value.toLowerCase(),
    );
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(name),
            Text('$quantityLabel · $quantity'),
            TextField(
              controller: reason,
              autofocus: true,
              maxLength: 250,
              decoration: InputDecoration(
                labelText: 'reason'.tr,
                counterText: '',
              ),
              onChanged: (_) => setState(() {}),
            ),
            if (saved.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final item in saved)
                    InputChip(
                      label: Text(item),
                      selected: value == item,
                      onPressed: removing
                          ? null
                          : () => setState(() {
                              reason.text = item;
                              remember = false;
                            }),
                      deleteButtonTooltipMessage: 'cart_forget_reason'.tr,
                      onDeleted: removing ? null : () => forget(item),
                    ),
                ],
              ),
            if (!alreadySaved)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('cart_remember_reason'.tr),
                value: remember,
                onChanged: (next) => setState(() => remember = next == true),
              ),
            if (error != null)
              Text(error!, style: TextStyle(color: colors.error)),
          ],
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: () => setState(() => showReason = false),
          child: Text('back'.tr),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          onPressed: value.isNotEmpty && !removing
              ? () => Navigator.pop<ItemDeletion>(context, (
                  quantity: quantity,
                  reason: value,
                  remember: remember && !alreadySaved,
                ))
              : null,
          child: Text('cart_delete'.tr),
        ),
      ]),
    );
  }
}
