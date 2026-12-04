import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../settings/admin_control_view.dart';
import '../../settings/operator_admin_screen.dart';
import '../manage_catalog_tree_screen.dart';

class ManagePosMenuScreen extends ManageCatalogTreeScreen {
  const ManagePosMenuScreen({super.key}) : super(title: 'manage_pos_menus');

  @override
  Widget headerAction(BuildContext context, {required bool enabled}) =>
      FilledButton.tonalIcon(
        onPressed: enabled ? () => _edit(context) : null,
        icon: const Icon(Icons.edit_outlined),
        label: Text('manage_edit_in_admin'.tr),
      );

  Future<void> _edit(BuildContext context) async {
    final c = controller;
    if (!c.service.allowed) return;
    await OperatorAdminScreen.open(
      context,
      c.service.register,
      catalogPage: AdminCatalogPage.posMenus,
    );
    if (!c.isClosed) await c.load();
  }
}
