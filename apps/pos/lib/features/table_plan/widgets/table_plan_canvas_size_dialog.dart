import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/dialog_action_bar.dart';
import '../../../ui/shared_widgets.dart';
import '../table_plan_controller.dart';
import '../table_plan_models.dart';

class TablePlanCanvasSizeDialog extends StatefulWidget {
  const TablePlanCanvasSizeDialog({
    super.key,
    required this.layout,
    required this.controller,
  });
  final TableLayout layout;
  final TablePlanController controller;

  @override
  State<TablePlanCanvasSizeDialog> createState() =>
      _TablePlanCanvasSizeDialogState();
}

class _TablePlanCanvasSizeDialogState extends State<TablePlanCanvasSizeDialog> {
  late final width = TextEditingController(
    text: dimensionText(widget.layout.width),
  );
  late final height = TextEditingController(
    text: dimensionText(widget.layout.height),
  );
  bool invalid = false;

  String dimensionText(double value) =>
      value == value.truncateToDouble() ? value.toStringAsFixed(0) : '$value';

  @override
  void dispose() {
    width.dispose();
    height.dispose();
    super.dispose();
  }

  void apply() {
    if (!widget.controller.canEdit) return;
    final applied = widget.controller.canvasSize(
      double.tryParse(width.text) ?? double.nan,
      double.tryParse(height.text) ?? double.nan,
    );
    if (applied) {
      Navigator.pop(context);
    } else {
      setState(() => invalid = true);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('table_plan_canvas_resize'.tr),
    scrollable: true,
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (invalid) const RegisterNotice('table_plan_canvas_size_invalid'),
          for (final (input, label) in [
            (width, 'table_plan_canvas_width'),
            (height, 'table_plan_canvas_height'),
          ])
            TextField(
              key: ValueKey(label),
              controller: input,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: label.tr),
              onSubmitted: (_) => apply(),
            ),
        ],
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
          child: Text('table_plan_apply_size'.tr),
        ),
      ),
    ]),
  );
}
