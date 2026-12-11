import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart';
import '../../../helpers/helper.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../sales/sales_register.dart';
import '../../table_plan/table_plan_controller.dart';
import '../../table_plan/table_plan_models.dart';
import 'create_table_group_widget.dart';
import 'create_table_widget.dart';
import 'edit_table_widget.dart';

class TableManagementActions {
  const TableManagementActions(this.controller, this.register);

  final TablePlanController controller;
  final SalesRegister register;

  Future<void> createTable(BuildContext context, String groupId) async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CreateTableWidget(
        groups: controller.groups.toList(),
        initialGroup: groupId,
        onCreate: controller.createTable,
      ),
    );
    if (created != true || !context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.seatingText('table_created'))));
    unawaited(register.refreshRegister());
  }

  Future<String?> createGroup(BuildContext context) async {
    final id = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CreateTableGroupWidget(onCreate: controller.createGroup),
    );
    if (id != null && context.mounted) unawaited(register.refreshRegister());
    return id;
  }

  Future<void> editTable(
    BuildContext context,
    Json table,
    TableAppearance appearance,
  ) async {
    final id = table['id'] as String;
    final generation = controller.scopeVersion;
    final updated = await showDialog<Json>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => EditTableWidget(
        groups: controller.groups.toList(),
        table: table,
        appearance: appearance,
        onSave: (group, code, appearance, commandId) => controller.editTable(
          id: id,
          groupId: group,
          code: code,
          appearance: appearance,
          commandId: commandId,
        ),
        onDelete: () => removeTable(dialogContext, table),
      ),
    );
    if (updated != null &&
        context.mounted &&
        generation == controller.scopeVersion) {
      _updateRegisterTable(id, updated);
    }
  }

  Future<bool> removeTable(BuildContext context, Json table) async {
    final id = table['id'] as String;
    final generation = controller.scopeVersion;
    bool current() => context.mounted && generation == controller.scopeVersion;
    try {
      while (current()) {
        final local = await register.database.hasLocalTableTransactions(id);
        if (!current()) return false;
        final removal = await controller.checkTableRemoval(id, local);
        if (!context.mounted || !current()) return false;
        final disable = removal.mode == TableRemovalMode.disable;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(context.seatingText(disable ? 'table_disable' : 'table_delete')),
            content: Text(
              context.seatingText(disable
                      ? removal.linked
                            ? 'table_disable_linked'
                            : 'table_disable_store'
                      : 'table_delete_confirm', {'name': tableLabel(table)}),
            ),
            actions: dialogActions([
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('cancel'.tr),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: Text(context.seatingText(disable ? 'table_disable' : 'cart_delete')),
              ),
            ]),
          ),
        );
        if (confirmed != true || !current()) return false;
        final currentLocal = await register.database.hasLocalTableTransactions(
          id,
        );
        if (!current()) return false;
        if (local != currentLocal) continue;
        try {
          await controller.removeTable(id, removal.mode, currentLocal);
        } on PosApiError catch (error) {
          if (error.code == 'TABLE_REMOVAL_CHANGED') continue;
          rethrow;
        }
        if (!context.mounted || !current()) return false;
        _updateRegisterTable(id, null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.seatingText(disable ? 'table_disabled' : 'table_deleted')),
          ),
        );
        return true;
      }
    } catch (error) {
      if (current()) {
        throw FormatException(
          error is PosApiError && error.status == 404
              ? 'table_not_available'
              : 'table_remove_failed',
        );
      }
    }
    return false;
  }

  Future<void> enableTable(BuildContext context, String id) async {
    final generation = controller.scopeVersion;
    try {
      await controller.enableTable(id);
    } on PosApiError catch (error) {
      throw FormatException(switch (error.status) {
        401 => 'SIGN_IN_REQUIRED',
        402 => 'READ_ONLY',
        403 => 'table_plan_access_denied',
        404 => 'table_not_available',
        _ => 'table_reenable_failed',
      });
    }
    if (!context.mounted || generation != controller.scopeVersion) return;
    unawaited(register.refreshRegister());
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.seatingText('table_reenabled'))));
  }

  void _updateRegisterTable(String id, Json? table) {
    final snapshot = register.snapshot.value;
    if (snapshot != null) {
      register.snapshot.value = {
        ...snapshot,
        'tables': [
          for (final row in jsonRows(snapshot['tables']))
            if (row['id'] != id) row else if (table != null) {...row, ...table},
        ],
      };
    }
    if (table == null) {
      unawaited(
        register.database.removeCachedTable(id).catchError(register.showError),
      );
    }
    unawaited(register.refreshRegister());
  }
}
