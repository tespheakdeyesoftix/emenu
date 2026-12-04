import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../shared/detail_dialog.dart';
import '../manage_catalog_tree_screen.dart';
import 'manage_category_controller.dart';
import 'manage_category_editor.dart';

class ManageCategoryScreen extends ManageCatalogTreeScreen {
  const ManageCategoryScreen({super.key}) : super(title: 'manage_categories');

  ManageCategoryController get categories =>
      controller as ManageCategoryController;

  @override
  bool get readOnly => super.readOnly || categories.readOnly.value;

  @override
  String? get notice => categories.supportsEdits.value == false
      ? 'manage_category_update_required'.tr
      : null;

  @override
  String? rowStatus(Json row) =>
      row['is_active'] == false || row['is_active'] == 0
      ? 'manage_category_inactive'.tr
      : null;

  @override
  Widget? addAction(BuildContext context) => categories.canEdit
      ? FloatingActionButton(
          heroTag: null,
          tooltip: 'manage_add_category'.tr,
          onPressed: () => _openEditor(context),
          child: const Icon(Icons.add),
        )
      : null;

  @override
  Widget? rowAction(BuildContext context, Json row) => categories.canEdit
      ? IconButton(
          tooltip: 'manage_edit_category'.tr,
          onPressed: () => _openEditor(context, row),
          icon: const Icon(Icons.edit_outlined),
        )
      : null;

  Future<void> _openEditor(BuildContext context, [Json? row]) async {
    final c = categories;
    if (!c.canEdit) return;
    final saved = await showResponsiveDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManageCategoryEditor(controller: c, row: row),
    );
    if (saved == true) {
      await c.reloadAfterEdit();
    } else if (saved == false) {
      await c.load();
    }
  }
}
