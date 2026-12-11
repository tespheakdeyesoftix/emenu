import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../shared/dialog_action_bar.dart';
import '../table_plan_controller.dart';
import '../table_plan_models.dart';

class TablePlanBulkSizeDialog extends StatefulWidget {
  const TablePlanBulkSizeDialog({super.key, required this.controller});
  final TablePlanController controller;

  @override
  State<TablePlanBulkSizeDialog> createState() =>
      _TablePlanBulkSizeDialogState();
}

class _TablePlanBulkSizeDialogState extends State<TablePlanBulkSizeDialog> {
  final form = GlobalKey<FormState>();
  late final width = TextEditingController(
    text: '${widget.controller.draft.value!.tables.first.width}',
  );
  late final height = TextEditingController(
    text: '${widget.controller.draft.value!.tables.first.height}',
  );

  @override
  void dispose() {
    width.dispose();
    height.dispose();
    super.dispose();
  }

  void apply() {
    if (!form.currentState!.validate()) return;
    if (widget.controller.resizeAll(
      double.parse(width.text),
      double.parse(height.text),
    )) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.seatingText('table_plan_resize_all')),
    content: SizedBox(
      width: 420,
      child: Form(
        key: form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Text(context.seatingText('table_plan_bulk_hint')),
              for (final (input, label, minimum, maximum) in [
                (
                  width,
                  'table_plan_table_width',
                  tablePlanMinWidth,
                  widget.controller.draft.value?.width ?? 0,
                ),
                (
                  height,
                  'table_plan_table_height',
                  tablePlanMinHeight,
                  widget.controller.draft.value?.height ?? 0,
                ),
              ])
                TextFormField(
                  key: ValueKey(label),
                  controller: input,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.seatingText(label),
                    errorMaxLines: 3,
                  ),
                  validator: (text) {
                    final value = double.tryParse(text ?? '');
                    return value == null ||
                            !value.isFinite ||
                            value < minimum ||
                            value > maximum
                        ? 'table_plan_bulk_invalid'.tr
                        : null;
                  },
                  onFieldSubmitted: (_) => apply(),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: dialogActions([
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
      Obx(
        () => FilledButton(
          onPressed: widget.controller.canEdit ? apply : null,
          child: Text(context.seatingText('table_plan_bulk_apply')),
        ),
      ),
    ]),
  );
}
