import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

import '../../../shared/seating_labels.dart';
import '../../../shared/dialog_action_bar.dart';

import 'dart:math' as math;

import '../table_plan_controller.dart';
import '../table_plan_models.dart';
import '../table_plan_image.dart';
import '../../../core/pos_api.dart';
import '../../sales/table/widgets/table_status_label.dart';
import 'table_plan_background.dart';
import 'table_plan_image_background.dart';

class TablePlanAppearanceDialog extends StatefulWidget {
  const TablePlanAppearanceDialog({
    super.key,
    required this.controller,
    this.pickImage,
  });
  final TablePlanController controller;
  final Future<XFile?> Function()? pickImage;
  @override
  State<TablePlanAppearanceDialog> createState() =>
      _TablePlanAppearanceDialogState();
}

class _TablePlanAppearanceDialogState extends State<TablePlanAppearanceDialog> {
  bool picking = false;
  String? uploadError;
  Future<void> upload() async {
    final c = widget.controller;
    if (picking || !c.canEdit) return;
    final generation = c.scopeVersion, group = c.selected.value?.id;
    setState(() {
      picking = true;
      uploadError = null;
    });
    try {
      final file =
          await (widget.pickImage?.call() ??
              ImagePicker().pickImage(
                source: ImageSource.gallery,
                requestFullMetadata: false,
              ));
      if (file == null) return;
      if (await file.length() > floorPlanSourceBytes) {
        throw const FormatException('table_plan_image_size_error');
      }
      final image = await prepareFloorPlanImage(await file.readAsBytes());
      if (!mounted ||
          c.scopeVersion != generation ||
          c.selected.value?.id != group ||
          !c.canEdit) {
        return;
      }
      await c.uploadImage(image);
    } catch (e) {
      if (mounted) {
        setState(
          () => uploadError = e is FormatException
              ? e.message
              : e is PosApiError && e.status == 404
              ? 'table_plan_image_server_update'
              : 'table_plan_image_upload_error',
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  final form = GlobalKey<FormState>();
  late final color = TextEditingController(
    text:
        widget.controller.draft.value?.tables
            .where((t) => t.tableId == widget.controller.selectedTable.value)
            .firstOrNull
            ?.backgroundColor ??
        '',
  );
  static const palette = [
    '#F5F5F5',
    '#F4E4CB',
    '#D9B99B',
    '#DBE8DD',
    '#DCE7F3',
    '#E8DFF0',
    '#F3DDE1',
    '#374151',
  ];

  @override
  void dispose() {
    color.dispose();
    super.dispose();
  }

  void apply(bool all) {
    if (!form.currentState!.validate()) return;
    widget.controller.setTableColor(
      color.text.trim().isEmpty ? null : color.text.trim(),
      all: all,
    );
    Navigator.pop(context);
  }

  Widget backgroundPresets(TablePlanBackgroundGroup group) => Obx(() {
    final layout = widget.controller.draft.value;
    final selected = layout?.image == null ? layout?.background : null;
    final canEdit = widget.controller.canEdit;
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final width = constraints.maxWidth;
        final columns = width >= 450
            ? 3
            : width >= 220
            ? 2
            : 1;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final preset in TablePlanBackground.values.where(
              (p) => p.group == group,
            ))
              SizedBox(
                width: (width - gap * (columns - 1)) / columns,
                child: Semantics(
                  selected: selected == preset,
                  child: OutlinedButton(
                    key: ValueKey('background-${preset.name}'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.all(8),
                      side: BorderSide(
                        width: selected == preset ? 2 : 1,
                        color: selected == preset
                            ? colors.primary
                            : colors.outlineVariant,
                      ),
                    ),
                    onPressed: canEdit
                        ? () => widget.controller.setBackground(preset)
                        : null,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        SizedBox(
                          height: 42,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: TablePlanBackgroundPainter(
                              preset,
                              plain: colors.surfaceContainerLow,
                            ),
                          ),
                        ),
                        Text(
                          'table_plan_background_${preset.name}'.tr,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !picking,
    child: AlertDialog(
      title: Text('table_plan_appearance'.tr),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Text(
                  'table_plan_background_label'.tr,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  'table_plan_image_guidance'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Obx(() {
                  final layout = widget.controller.draft.value;
                  final factor =
                      2400 / math.max(layout?.width ?? 1, layout?.height ?? 1);
                  return Text(
                    'table_plan_image_recommended'.trParams({
                      'width': '${((layout?.width ?? 1) * factor).round()}',
                      'height': '${((layout?.height ?? 1) * factor).round()}',
                    }),
                    style: Theme.of(context).textTheme.bodySmall,
                  );
                }),
                Obx(
                  () => OutlinedButton.icon(
                    key: const ValueKey('table-plan-upload-image'),
                    onPressed: widget.controller.canEdit && !picking
                        ? upload
                        : null,
                    icon: picking
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.upload_file),
                    label: Text(
                      (picking
                              ? 'table_plan_image_uploading'
                              : 'table_plan_image_upload')
                          .tr,
                    ),
                  ),
                ),
                if (uploadError != null)
                  Text(
                    uploadError!.tr,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                Obx(() {
                  final image = widget.controller.draft.value?.image;
                  if (image == null) return const SizedBox.shrink();
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 110,
                        width: double.infinity,
                        child: TablePlanImageBackground(
                          image: image,
                          groupId: widget.controller.selected.value?.id,
                        ),
                      ),
                      Text('${image.width} × ${image.height} px'),
                      TextButton.icon(
                        key: const ValueKey('table-plan-remove-image'),
                        onPressed: widget.controller.canEdit && !picking
                            ? widget.controller.removeImage
                            : null,
                        icon: const Icon(Icons.image_not_supported_outlined),
                        label: Text('table_plan_image_remove'.tr),
                      ),
                    ],
                  );
                }),
                backgroundPresets(TablePlanBackgroundGroup.classic),
                Text(
                  'table_plan_khmer_patterns'.tr,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                backgroundPresets(TablePlanBackgroundGroup.khmer),
                Text(
                  'table_plan_bold_patterns'.tr,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                backgroundPresets(TablePlanBackgroundGroup.bold),
                Text(
                  'table_plan_background_advice'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Divider(),
                Text(
                  context.seatingText('table_plan_table_color'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  context.seatingText('table_plan_color_hint'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final hex in palette)
                      IconButton(
                        key: ValueKey('table-color-$hex'),
                        tooltip: hex,
                        isSelected: color.text.toUpperCase() == hex,
                        onPressed: () => setState(() => color.text = hex),
                        icon: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: Color(
                              int.parse(hex.substring(1), radix: 16) |
                                  0xff000000,
                            ),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Theme.of(context).colorScheme.outline,
                            ),
                          ),
                          child: color.text.toUpperCase() == hex
                              ? Icon(
                                  Icons.check,
                                  size: 18,
                                  color: tableStatusForeground(
                                    Color(
                                      int.parse(hex.substring(1), radix: 16) |
                                          0xff000000,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
                TextFormField(
                  key: const ValueKey('table-plan-color-hex'),
                  controller: color,
                  decoration: InputDecoration(
                    labelText: 'table_plan_custom_color'.tr,
                    hintText: '#D9B99B',
                    suffixIcon: IconButton(
                      tooltip: 'table_plan_default_color'.tr,
                      onPressed: () => setState(() => color.clear()),
                      icon: const Icon(Icons.restart_alt),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (text) =>
                      text == null ||
                          text.trim().isEmpty ||
                          RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(text.trim())
                      ? null
                      : 'table_plan_color_invalid'.tr,
                ),
                Obx(
                  () => DialogActionBar(
                    children: [
                      OutlinedButton(
                        key: const ValueKey('table-plan-color-selected'),
                        onPressed:
                            widget.controller.canEdit &&
                                widget.controller.selectedTable.value != null
                            ? () => apply(false)
                            : null,
                        child: Text(context.seatingText('table_plan_color_apply_selected')),
                      ),
                      FilledButton(
                        key: const ValueKey('table-plan-color-all'),
                        onPressed:
                            widget.controller.canEdit &&
                                (widget
                                        .controller
                                        .draft
                                        .value
                                        ?.tables
                                        .isNotEmpty ??
                                    false)
                            ? () => apply(true)
                            : null,
                        child: Text(context.seatingText('table_plan_bulk_apply')),
                      ),
                    ],
                  ),
                ),
                Text(
                  'table_plan_appearance_save_hint'.tr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: picking ? null : () => Navigator.pop(context),
          child: Text('close'.tr),
        ),
      ],
    ),
  );
}
