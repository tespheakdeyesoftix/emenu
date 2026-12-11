import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../shared/color_picker_dialog_widget.dart';
import '../../../shared/forms/app_selection_field.dart';
import '../../table_plan/table_plan_models.dart';

class TableAppearanceFields extends StatelessWidget {
  const TableAppearanceFields({
    super.key,
    required this.appearance,
    required this.onChanged,
  });

  final TableAppearance appearance;
  final ValueChanged<TableAppearance>? onChanged;

  Color? get _color {
    final hex = appearance.color;
    return hex == null
        ? null
        : Color(0xff000000 | int.parse(hex.substring(1), radix: 16));
  }

  Future<void> _pickColor(BuildContext context) async {
    final selected = await showDialog<Color>(
      context: context,
      builder: (context) => ColorPickerDialogWidget(
        title: context.seatingText('table_plan_table_color'),
        initialColor: _color ?? Theme.of(context).colorScheme.surface,
        swatches: const [
          Color(0xfff5f5f5),
          Color(0xfff4e4cb),
          Color(0xffd9b99b),
          Color(0xffdbe8dd),
          Color(0xffdce7f3),
          Color(0xffe8dff0),
        ],
      ),
    );
    if (context.mounted && selected != null) {
      onChanged?.call((shape: appearance.shape, color: colorHex(selected)));
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [
      AppSelectionField<TablePlanShape>(
        label: context.seatingKey('table_shape'),
        initialValue: appearance.shape,
        isExpanded: true,
        items: [
          for (final shape in TablePlanShape.values)
            DropdownMenuItem(
              value: shape,
              child: Text('table_plan_shape_${shape.wireName}'.tr),
            ),
        ],
        onChanged: onChanged == null
            ? null
            : (shape) => onChanged!((shape: shape!, color: appearance.color)),
      ),
      OutlinedButton.icon(
        onPressed: onChanged == null ? null : () => _pickColor(context),
        icon: _color == null
            ? const Icon(Icons.palette_outlined)
            : Icon(Icons.circle, color: _color),
        label: Text(appearance.color ?? context.seatingText('table_plan_table_color')),
      ),
      if (appearance.color != null)
        TextButton(
          onPressed: onChanged == null
              ? null
              : () => onChanged!((shape: appearance.shape, color: null)),
          child: Text('table_plan_default_color'.tr),
        ),
    ],
  );
}
