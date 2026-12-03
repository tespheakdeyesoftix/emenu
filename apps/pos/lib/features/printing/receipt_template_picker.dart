import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../shared/dialog_action_bar.dart';
import 'templates/pos_receipt.dart';

class ReceiptTemplatePicker extends StatelessWidget {
  const ReceiptTemplatePicker({
    super.key,
    required this.templates,
    required this.onChanged,
    this.initialSelection,
  });
  final List<PosReceiptSettings> templates;
  final ValueChanged<PosReceiptSettings> onChanged;
  final PosReceiptSettings? initialSelection;

  @override
  Widget build(BuildContext context) =>
      DropdownButtonFormField<PosReceiptSettings>(
        initialValue: initialSelection ?? templates.first,
        isExpanded: true,
        decoration: InputDecoration(labelText: 'receipt_template_name'.tr),
        items: [
          for (final template in templates)
            DropdownMenuItem(
              value: template,
              child: Text(
                template.templateName.isEmpty
                    ? template.design.label.tr
                    : template.templateName,
              ),
            ),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      );
}

Future<PosReceiptSettings?> chooseReceiptTemplate(
  BuildContext context,
  List<PosReceiptSettings> templates, {
  String? confirmation,
  String? confirmationTitle,
  String? confirmationAction,
  String? preferredName,
}) {
  if (confirmation == null) {
    return showDialog<PosReceiptSettings>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('receipt_template_name'.tr),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
            for (final template in templates)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.receipt_long_outlined),
                  title: Text(template.templateName.isEmpty
                      ? template.design.label.tr : template.templateName),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(ctx, template),
                ),
              ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text('cancel'.tr))],
      ),
    );
  }
  var selected = preferredReceiptTemplate(templates, preferredName);
  return showDialog<PosReceiptSettings>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(confirmationTitle ?? 'payment_pay_and_print'.tr),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(confirmation),
            if (templates.length > 1) ...[
              const SizedBox(height: 16),
              ReceiptTemplatePicker(
              templates: templates,
              initialSelection: selected,
              onChanged: (value) => selected = value,
              ),
            ],
          ],
        ),
      ),
      actions: dialogActions([
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text('cancel'.tr),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, selected),
          child: Text(confirmationAction ?? 'confirm'.tr),
        ),
      ]),
    ),
  );
}

PosReceiptSettings preferredReceiptTemplate(List<PosReceiptSettings> templates, String? name) =>
    templates.where((template) => template.templateName == name).firstOrNull ?? templates.first;
