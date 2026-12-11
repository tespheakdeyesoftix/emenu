import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../printing/receipt_bill_info.dart';

class ReceiptBillInfoEditor extends StatefulWidget {
  const ReceiptBillInfoEditor({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final ReceiptBillInfo value;
  final ValueChanged<ReceiptBillInfo> onChanged;
  @override
  State<ReceiptBillInfoEditor> createState() => _ReceiptBillInfoEditorState();
}

class _ReceiptBillInfoEditorState extends State<ReceiptBillInfoEditor> {
  late final widths = List.of(widget.value.columnWidths);
  // Keep cells outside the visible rectangle while the cashier tries different sizes.
  late final draft = <(int, int), BillInfoCell?>{
    for (final (r, row) in widget.value.cells.indexed)
      for (final (c, cell) in row.indexed) (r, c): cell,
  };
  int get rows => widget.value.cells.length;
  int get columns => widget.value.cells.first.length;

  void publish(int height, int width, {bool? equalLabelWidths}) =>
      widget.onChanged(
        ReceiptBillInfo(
          [
            for (var r = 0; r < height; r++)
              [for (var c = 0; c < width; c++) draft[(r, c)]],
          ],
          List.unmodifiable(widths),
          equalLabelWidths ?? widget.value.equalLabelWidths,
        ),
      );

  Future<void> edit(int r, int c) async {
    final result = await showDialog<({BillInfoCell? cell})>(
      context: context,
      builder: (_) =>
          _CellEditor(cell: draft[(r, c)], row: r + 1, column: c + 1),
    );
    if (result == null || !mounted) return;
    draft[(r, c)] = result.cell;
    publish(rows, columns);
  }

  Widget dimension(
    String label,
    int value,
    int max,
    ValueChanged<int> change,
  ) => DropdownButtonFormField<int>(
    initialValue: value,
    decoration: InputDecoration(labelText: label.tr),
    items: [
      for (var n = 1; n <= max; n++)
        DropdownMenuItem(value: n, child: Text('$n')),
    ],
    onChanged: (value) {
      if (value != null) change(value);
    },
  );

  bool get touchDrag => switch (Theme.of(context).platform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => true,
    _ => false,
  };

  Widget gridCell(int r, int c, BillInfoCell? cell) {
    final position = (r, c);
    final label = cell == null
        ? 'bill_cell_empty'.tr
        : cell.label.isEmpty
        ? context.seatingText('bill_field_${cell.field.name}')
        : cell.label;
    return DragTarget<(int, int)>(
      onWillAcceptWithDetails: (details) => details.data != position,
      onAcceptWithDetails: (details) {
        final source = details.data;
        final moved = draft[source];
        if (moved == null || source == position) return;
        draft[source] = draft[position];
        draft[position] = moved;
        publish(rows, columns);
      },
      builder: (context, hovering, _) {
        final button = OutlinedButton(
          key: ValueKey('bill_cell_${r}_$c'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            backgroundColor: hovering.isEmpty
                ? null
                : Theme.of(context).colorScheme.secondaryContainer,
          ),
          onPressed: () => edit(r, c),
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        );
        if (cell == null) return button;
        final feedback = Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
          ),
        );
        if (touchDrag) {
          return LongPressDraggable<(int, int)>(
            data: position,
            maxSimultaneousDrags: 1,
            feedback: feedback,
            child: button,
          );
        }
        return Draggable<(int, int)>(
          data: position,
          maxSimultaneousDrags: 1,
          feedback: feedback,
          child: button,
        );
      },
    );
  }

  Widget widthControls() {
    final total = widths.take(columns).reduce((a, b) => a + b);
    return Column(
      children: [
        for (var c = 0; c < columns; c++)
          Row(
            children: [
              Text('bill_column_width'.trParams({'column': '${c + 1}'})),
              Expanded(
                child: Slider(
                  key: ValueKey('bill_width_$c'),
                  min: ReceiptBillInfo.minWidth.toDouble(),
                  max: ReceiptBillInfo.maxWidth.toDouble(),
                  divisions:
                      ReceiptBillInfo.maxWidth - ReceiptBillInfo.minWidth,
                  value: widths[c].toDouble(),
                  semanticFormatterCallback: (v) =>
                      '${(100 * v / (total - widths[c] + v)).round()}%',
                  onChanged: (v) {
                    widths[c] = v.round();
                    publish(rows, columns);
                  },
                ),
              ),
              SizedBox(
                width: 40,
                child: Text(
                  '${(100 * widths[c] / total).round()}%',
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: Text('receipt_bill_info'.tr),
    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
    childrenPadding: const EdgeInsets.only(bottom: 12),
    children: [
      Row(
        children: [
          Expanded(
            child: dimension(
              'bill_grid_rows',
              rows,
              ReceiptBillInfo.maxRows,
              (n) => publish(n, columns),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: dimension(
              'bill_grid_columns',
              columns,
              ReceiptBillInfo.maxColumns,
              (n) => publish(rows, n),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('bill_equal_label_widths'.tr),
        subtitle: Text('bill_equal_label_hint'.tr),
        value: widget.value.equalLabelWidths,
        onChanged: (value) => publish(rows, columns, equalLabelWidths: value),
      ),
      if (rows * columns > 1)
        Text(
          (touchDrag ? 'bill_grid_touch_drag' : 'bill_grid_drag').tr,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      for (final (r, row) in widget.value.cells.indexed)
        Row(
          children: [
            for (final (c, cell) in row.indexed)
              Expanded(
                flex: widths[c],
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: gridCell(r, c, cell),
                ),
              ),
          ],
        ),
      if (columns > 1) widthControls(),
    ],
  );
}

class _CellEditor extends StatefulWidget {
  const _CellEditor({
    required this.cell,
    required this.row,
    required this.column,
  });
  final BillInfoCell? cell;
  final int row, column;
  @override
  State<_CellEditor> createState() => _CellEditorState();
}

class _CellEditorState extends State<_CellEditor> {
  late BillInfoField? field = widget.cell?.field;
  late final label = TextEditingController(text: widget.cell?.label ?? '');
  late BillInfoAlign labelAlign = widget.cell?.labelAlign ?? BillInfoAlign.left;
  late BillInfoAlign valueAlign = widget.cell?.valueAlign ?? BillInfoAlign.left;
  late bool stacked = widget.cell?.stacked ?? false;
  late BillValueFormat format = widget.cell?.format ?? BillValueFormat.standard;

  @override
  void dispose() {
    label.dispose();
    super.dispose();
  }

  Widget alignment(
    String title,
    BillInfoAlign value,
    ValueChanged<BillInfoAlign> change,
  ) => DropdownButtonFormField<BillInfoAlign>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: title.tr),
    items: [
      for (final a in BillInfoAlign.values)
        DropdownMenuItem(value: a, child: Text('bill_align_${a.name}'.tr)),
    ],
    onChanged: (a) {
      if (a != null) setState(() => change(a));
    },
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      'bill_cell_position'.trParams({
        'row': '${widget.row}',
        'column': '${widget.column}',
      }),
    ),
    scrollable: true,
    content: SizedBox(
      width: 390,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: field?.name ?? '',
            isExpanded: true,
            decoration: InputDecoration(labelText: 'bill_cell_field'.tr),
            items: [
              DropdownMenuItem(value: '', child: Text('bill_cell_empty'.tr)),
              for (final f in BillInfoField.values)
                DropdownMenuItem(
                  value: f.name,
                  child: Text(context.seatingText('bill_field_${f.name}')),
                ),
            ],
            onChanged: (id) => setState(() {
              final previous = field;
              field = BillInfoField.values
                  .where((f) => f.name == id)
                  .firstOrNull;
              if (label.text.isEmpty ||
                  (previous != null &&
                      label.text == context.seatingText('bill_field_${previous.name}'))) {
                label.text = field == null
                    ? ''
                    : context.seatingText('bill_field_${field!.name}');
              }
              if (field?.formats.contains(format) != true) {
                format = BillValueFormat.standard;
              }
            }),
          ),
          if (field != null) ...[
            const SizedBox(height: 12),
            TextField(
              controller: label,
              maxLength: BillInfoCell.maxLabelLength,
              decoration: InputDecoration(labelText: 'bill_cell_label'.tr),
            ),
            Row(
              children: [
                Expanded(
                  child: alignment(
                    'bill_cell_label_align',
                    labelAlign,
                    (a) => labelAlign = a,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: alignment(
                    'bill_cell_value_align',
                    valueAlign,
                    (a) => valueAlign = a,
                  ),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('bill_cell_stacked'.tr),
              value: stacked,
              onChanged: (v) => setState(() => stacked = v),
            ),
            if (field!.formats.length > 1)
              DropdownButtonFormField<BillValueFormat>(
                key: ValueKey(field),
                initialValue: format,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'bill_cell_format'.tr),
                items: [
                  for (final f in field!.formats)
                    DropdownMenuItem(
                      value: f,
                      child: Text('bill_format_${f.name}'.tr),
                    ),
                ],
                onChanged: (f) {
                  if (f != null) setState(() => format = f);
                },
              ),
          ],
        ],
      ),
    ),
    actions: dialogActions([
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('cancel'.tr),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (
          cell: field == null
              ? null
              : BillInfoCell(
                  field!,
                  label: label.text.trim(),
                  labelAlign: labelAlign,
                  valueAlign: valueAlign,
                  stacked: stacked,
                  format: format,
                ),
        )),
        child: Text('bill_cell_apply'.tr),
      ),
    ]),
  );
}
