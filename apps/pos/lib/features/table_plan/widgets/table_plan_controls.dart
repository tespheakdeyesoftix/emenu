import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../table_plan_models.dart';

class TablePlanControls extends StatefulWidget {
  const TablePlanControls({
    super.key,
    required this.layout,
    required this.enabled,
    required this.onSize,
    required this.onShape,
    required this.onResizeAll,
    required this.onAppearance,
    this.selection,
  });
  final TableLayout layout;
  final bool enabled;
  final TablePlacement? selection;
  final void Function(double, double) onSize;
  final ValueChanged<TablePlanShape> onShape;
  final VoidCallback onResizeAll;
  final VoidCallback onAppearance;
  @override
  State<TablePlanControls> createState() => _TablePlanControlsState();
}

class _TablePlanControlsState extends State<TablePlanControls> {
  late final width = TextEditingController(
    text: '${widget.layout.width.toInt()}',
  );
  late final height = TextEditingController(
    text: '${widget.layout.height.toInt()}',
  );
  @override
  void didUpdateWidget(TablePlanControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.layout.width != widget.layout.width) {
      width.text = '${widget.layout.width.toInt()}';
    }
    if (oldWidget.layout.height != widget.layout.height) {
      height.text = '${widget.layout.height.toInt()}';
    }
  }

  @override
  void dispose() {
    width.dispose();
    height.dispose();
    super.dispose();
  }

  void apply() => widget.onSize(
    double.tryParse(width.text) ?? double.nan,
    double.tryParse(height.text) ?? double.nan,
  );
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (input, label) in [
        (width, 'table_plan_canvas_width'),
        (height, 'table_plan_canvas_height'),
      ])
        SizedBox(
          width: 150,
          child: TextField(
            controller: input,
            enabled: widget.enabled,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: label.tr),
            onSubmitted: (_) => apply(),
          ),
        ),
      OutlinedButton(
        onPressed: widget.enabled ? apply : null,
        child: Text('table_plan_apply_size'.tr),
      ),
      DropdownButton<TablePlanShape>(
        value: widget.selection?.shape,
        hint: Text('table_plan_select_table'.tr),
        items: [
          for (final shape in TablePlanShape.values)
            DropdownMenuItem(
              value: shape,
              child: Text('table_plan_shape_${shape.wireName}'.tr),
            ),
        ],
        onChanged: widget.enabled && widget.selection != null
            ? (value) {
                if (value != null) widget.onShape(value);
              }
            : null,
      ),
      OutlinedButton.icon(
        key: const ValueKey('table-plan-resize-all'),
        onPressed: widget.enabled && widget.layout.tables.isNotEmpty
            ? widget.onResizeAll
            : null,
        icon: const Icon(Icons.aspect_ratio),
        label: Text('table_plan_resize_all'.tr),
      ),
      OutlinedButton.icon(
        key: const ValueKey('table-plan-appearance'),
        onPressed: widget.enabled ? widget.onAppearance : null,
        icon: const Icon(Icons.palette_outlined),
        label: Text('table_plan_appearance'.tr),
      ),
    ],
  );
}
