import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../core/pos_api.dart';
import '../../../shared/dialog_action_bar.dart';
import '../../../helpers/helper.dart';
import '../../manages/table_management/create_table_group_widget.dart';
import '../../manages/table_management/create_table_widget.dart';
import '../../manages/table_management/edit_table_widget.dart';
import '../../sales/sale/sale_service.dart';
import '../../sales/table/widgets/table_elapsed_clock.dart';
import '../table_plan_controller.dart';
import '../table_plan_models.dart';
import 'spatial_table_plan.dart';
import 'table_plan_canvas.dart';
import 'table_plan_canvas_size_dialog.dart';
import 'table_plan_group_chips.dart';
import 'table_plan_bulk_size_dialog.dart';
import 'table_plan_appearance_dialog.dart';

enum _LeaveChoice { save, discard, cancel }

class TablePlanEditor extends StatefulWidget {
  const TablePlanEditor({
    super.key,
    required this.controller,
    required this.sales,
    this.initialGroup,
  });
  final TablePlanController controller;
  final SaleService sales;
  final String? initialGroup;

  static Future<void> open(
    BuildContext context,
    TablePlanController controller,
    SaleService sales,
  ) async {
    if (controller.editing.value) return;
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => TablePlanEditor(
          controller: controller,
          sales: sales,
          initialGroup: sales.tableGroupId.value,
        ),
      ),
    );
  }

  @override
  State<TablePlanEditor> createState() => _TablePlanEditorState();
}

class _TablePlanEditorState extends State<TablePlanEditor> {
  TablePlanController get c => widget.controller;
  bool leaving = false;
  bool showGrid = false;
  bool removing = false;
  @override
  void initState() {
    super.initState();
    unawaited(c.begin(widget.initialGroup));
  }

  @override
  void dispose() {
    c.finish();
    super.dispose();
  }

  Future<bool> confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title.tr),
          content: Text(message.tr),
          actions: dialogActions([
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('cancel'.tr),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('confirm'.tr),
            ),
          ]),
        ),
      ) ??
      false;
  Future<bool> save() async {
    var allowUnplaced = false;
    if (c.pending.value == null &&
        !c.resetRequested.value &&
        c.unplaced.isNotEmpty) {
      allowUnplaced = await confirm(
        'table_plan_unplaced',
        'table_plan_unplaced_confirm',
      );
      if (!allowUnplaced) return false;
    }
    return c.save(allowUnplaced: allowUnplaced);
  }

  Future<bool> canLeave() async {
    if (!c.dirty) return true;
    final choice = await showDialog<_LeaveChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('table_plan_unsaved'.tr),
        content: Text(
          (c.pending.value == null
                  ? 'table_plan_leave_hint'
                  : 'table_plan_uncertain')
              .tr,
        ),
        actions: dialogActions([
          TextButton(
            onPressed: () => Navigator.pop(context, _LeaveChoice.cancel),
            child: Text('cancel'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _LeaveChoice.discard),
            child: Text('discard'.tr),
          ),
          FilledButton(
            onPressed: c.online.value && !c.conflicted.value
                ? () => Navigator.pop(context, _LeaveChoice.save)
                : null,
            child: Text('save'.tr),
          ),
        ]),
      ),
    );
    if (choice == _LeaveChoice.discard) {
      c.discard();
      return true;
    }
    if (choice == _LeaveChoice.save) return save();
    return false;
  }

  Future<void> leave([String? group]) async {
    if (leaving || removing || c.saving.value || c.loading.value) return;
    setState(() => leaving = true);
    try {
      if (!await canLeave() || !mounted) return;
      if (group == null) {
        Navigator.pop(context);
      } else if (await c.selectGroup(group)) {
        widget.sales.tableGroupId.value = group;
      }
    } finally {
      if (mounted) setState(() => leaving = false);
    }
  }

  Future<void> retryLoad() async {
    if (c.selected.value case final group?) {
      await c.selectGroup(group.id);
    } else {
      c.finish();
      await c.begin(widget.initialGroup);
    }
  }

  Future<void> createTable(String groupId) async {
    final created = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CreateTableWidget(
        groups: c.groups.toList(),
        initialGroup: groupId,
        onCreate: c.createTable,
      ),
    );
    if (created != true || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('table_created'.tr)));
    unawaited(widget.sales.register.refreshRegister());
  }

  Future<void> createGroup() async {
    final id = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CreateTableGroupWidget(onCreate: c.createGroup),
    );
    if (id == null || !mounted) return;
    if (c.selected.value == null) await leave(id);
    unawaited(widget.sales.register.refreshRegister());
  }

  Future<void> reorderGroups(int from, int to) async {
    if (await c.reorderGroups(from, to) && mounted) {
      unawaited(widget.sales.register.refreshRegister());
    }
  }

  Future<void> editTable(Json table, TablePlacement placement) async {
    final id = table['id'] as String;
    final updated = await showDialog<Json>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EditTableWidget(
        groups: c.groups.toList(),
        table: table,
        appearance: (shape: placement.shape, color: placement.backgroundColor),
        onSave: (group, code, appearance, commandId) => c.editTable(
          id: id,
          groupId: group,
          code: code,
          appearance: appearance,
          commandId: commandId,
        ),
        onDelete: () => removeTable(table, reportErrorInDialog: true),
      ),
    );
    if (updated == null || !mounted) return;
    updateRegisterTable(id, updated);
  }

  Future<bool> removeTable(
    Json table, {
    bool reportErrorInDialog = false,
  }) async {
    if (removing) return false;
    final id = table['id'] as String;
    final generation = c.scopeVersion;
    final register = widget.sales.register;
    setState(() => removing = true);
    try {
      while (mounted && generation == c.scopeVersion) {
        final local = await register.database.hasLocalTableTransactions(id);
        final removal = await c.checkTableRemoval(id, local);
        if (!mounted || generation != c.scopeVersion) return false;
        final disable = removal.mode == TableRemovalMode.disable;
        final action = disable ? 'table_disable' : 'cart_delete';
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text((disable ? 'table_disable' : 'table_delete').tr),
            content: Text(
              (disable
                      ? removal.linked
                            ? 'table_disable_linked'
                            : 'table_disable_store'
                      : 'table_delete_confirm')
                  .trParams({'name': tableLabel(table)}),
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
                child: Text(action.tr),
              ),
            ]),
          ),
        );
        if (confirmed != true || !mounted || generation != c.scopeVersion) {
          return false;
        }
        final currentLocal = await register.database.hasLocalTableTransactions(
          id,
        );
        if (local != currentLocal) continue;
        try {
          await c.removeTable(id, removal.mode, currentLocal);
        } on PosApiError catch (error) {
          if (error.code == 'TABLE_REMOVAL_CHANGED') continue;
          rethrow;
        }
        if (!mounted || generation != c.scopeVersion) return false;
        updateRegisterTable(id, null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text((disable ? 'table_disabled' : 'table_deleted').tr),
          ),
        );
        return true;
      }
    } catch (error) {
      if (mounted && generation == c.scopeVersion) {
        final message = error is PosApiError && error.status == 404
            ? 'table_not_available'
            : 'table_remove_failed';
        if (reportErrorInDialog) throw FormatException(message);
        c.error.value = message;
      }
    } finally {
      if (mounted) setState(() => removing = false);
    }
    return false;
  }

  void updateRegisterTable(String id, Json? table) {
    final register = widget.sales.register;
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

  Widget _tableActionDock({
    required ({Json table, TablePlacement placement})? selection,
    required bool enabled,
  }) => Card.outlined(
    key: const ValueKey('table-plan-table-actions'),
    margin: EdgeInsets.zero,
    elevation: 4,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selection != null)
            TextButton.icon(
              key: const ValueKey('table-plan-edit-table'),
              onPressed: enabled
                  ? () => editTable(selection.table, selection.placement)
                  : null,
              icon: const Icon(Icons.edit_outlined),
              label: Text('table_edit_action'.tr),
            ),
          TextButton.icon(
            key: const ValueKey('table-plan-resize-all'),
            onPressed: enabled
                ? () => showDialog<void>(
                    context: context,
                    builder: (_) => TablePlanBulkSizeDialog(controller: c),
                  )
                : null,
            icon: const Icon(Icons.aspect_ratio),
            label: Text('table_plan_resize_all'.tr),
          ),
          if (selection != null)
            TextButton.icon(
              key: const ValueKey('table-plan-remove-table'),
              onPressed: enabled ? () => removeTable(selection.table) : null,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              icon: const Icon(Icons.delete_outline),
              label: Text('cart_delete'.tr),
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(leave());
    },
    child: LayoutBuilder(
      builder: (context, box) => Obx(() {
        final large = box.maxWidth >= tablePlanBreakpoint;
        final enabled = c.canEdit && large && !leaving && !removing;
        final selected = c.selected.value;
        final canNavigate =
            !c.loading.value && !c.saving.value && !leaving && !removing;
        final capabilities = widget.sales.context['capabilities'] as Map?;
        final canManage = large && widget.sales.register.canAccessSettings;
        final showCreate = canManage && capabilities?['table_creation'] == true;
        final showGroups =
            canManage && capabilities?['table_group_management'] == true;
        final manageGroups = showGroups && c.canManageGroups && canNavigate;
        final counts = <String, int>{};
        for (final table in c.tables) {
          if (table['group_id'] case final String id) {
            counts.update(id, (count) => count + 1, ifAbsent: () => 1);
          }
        }
        final layout = c.draft.value;
        final selection = layout?.tables
            .where((t) => t.tableId == c.selectedTable.value)
            .firstOrNull;
        final tables = c.activeTables;
        final byId = {for (final table in tables) table['id'] as String: table};
        final selectedTable = byId[selection?.tableId];
        final showTableActions =
            canManage &&
            capabilities?['table_management'] == true &&
            selectedTable != null;
        final totals = widget.sales.tableSaleTotals(tables);
        final colors = widget.sales.config['table_status_colors'];
        return Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              icon: const BackButtonIcon(),
              onPressed: canNavigate ? () => unawaited(leave()) : null,
            ),
            title: Text('table_plan_management'.tr),
            actions: [
              OutlinedButton.icon(
                key: const ValueKey('table-plan-reset'),
                icon: const Icon(Icons.restart_alt),
                onPressed: enabled
                    ? () async {
                        if (await confirm(
                              'table_plan_reset',
                              'table_plan_reset_hint',
                            ) &&
                            mounted) {
                          c.reset();
                        }
                      }
                    : null,
                label: Text('table_plan_reset'.tr),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: FilledButton.icon(
                  key: const ValueKey('table-plan-save'),
                  icon: const Icon(Icons.save_outlined),
                  onPressed:
                      large &&
                          c.online.value &&
                          !c.readOnly.value &&
                          c.supported.value &&
                          !c.loading.value &&
                          !c.saving.value &&
                          !c.conflicted.value &&
                          !leaving &&
                          !removing &&
                          (c.dirty ||
                              (selected?.layout == null && layout != null))
                      ? save
                      : null,
                  label: Text(
                    (c.saving.value
                            ? 'table_plan_saving'
                            : c.pending.value != null
                            ? 'table_plan_retry_save'
                            : 'save')
                        .tr,
                  ),
                ),
              ),
            ],
          ),
          body: SafeArea(
            minimum: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                if (c.loading.value || c.saving.value)
                  const LinearProgressIndicator(),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: TablePlanGroupChips(
                        groups: c.groups.toList(),
                        counts: counts,
                        selectedId: selected?.id,
                        onSelect: canNavigate
                            ? (id) {
                                if (id != selected?.id) unawaited(leave(id));
                              }
                            : null,
                        showManagement: showGroups,
                        onAdd: manageGroups ? createGroup : null,
                        onReorder: manageGroups ? reorderGroups : null,
                      ),
                    ),
                    if (c.dirty) Chip(label: Text('table_plan_unsaved'.tr)),
                  ],
                ),
                if (!c.online.value)
                  _notice('table_plan_online_required', error: true),
                if (!large) _notice('table_plan_large_screen', error: true),
                if (c.readOnly.value) _notice('READ_ONLY', error: true),
                if (c.error.value case final error?)
                  _notice(error, error: true),
                if (c.notice.value case final notice?) _notice(notice),
                if (c.pending.value != null) _notice('table_plan_uncertain'),
                if (c.conflicted.value)
                  Wrap(
                    spacing: 12,
                    children: [
                      OutlinedButton(
                        onPressed: c.online.value && !c.loading.value
                            ? () => c.resolveConflict(keepDraft: false)
                            : null,
                        child: Text('table_plan_reload_latest'.tr),
                      ),
                      OutlinedButton(
                        onPressed: c.online.value && !c.loading.value
                            ? () async {
                                if (await confirm(
                                      'table_plan_reconcile',
                                      'table_plan_reconcile_hint',
                                    ) &&
                                    mounted) {
                                  await c.resolveConflict(keepDraft: true);
                                }
                              }
                            : null,
                        child: Text('table_plan_reconcile'.tr),
                      ),
                    ],
                  ),
                if (c.error.value != null &&
                    c.pending.value == null &&
                    !c.conflicted.value &&
                    !c.dirty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: c.loading.value ? null : retryLoad,
                      child: Text('refresh'.tr),
                    ),
                  ),
                if (selected != null && tables.isEmpty && !c.loading.value)
                  _notice('no_tables'),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      !large
                          ? const SizedBox.shrink()
                          : layout == null
                          ? Center(
                              child: Text(
                                (c.resetRequested.value
                                        ? 'table_plan_reset_pending'
                                        : c.loading.value
                                        ? 'table_plan_loading'
                                        : c.groups.isEmpty
                                        ? 'table_plan_no_groups'
                                        : 'no_tables')
                                    .tr,
                              ),
                            )
                          : TableElapsedClock(
                              builder: (context, now) => TablePlanCanvas(
                                layout: layout,
                                groupId: selected?.id,
                                fitWidth: true,
                                editable: enabled,
                                showGrid: showGrid,
                                onGridChanged: (value) =>
                                    setState(() => showGrid = value),
                                dockActions: [
                                  IconButton(
                                    key: const ValueKey(
                                      'table-plan-canvas-resize',
                                    ),
                                    tooltip: 'table_plan_canvas_resize'.tr,
                                    icon: const Icon(
                                      Icons.photo_size_select_large_outlined,
                                    ),
                                    onPressed: enabled
                                        ? () => showDialog<void>(
                                            context: context,
                                            builder: (_) =>
                                                TablePlanCanvasSizeDialog(
                                                  controller: c,
                                                  layout: layout,
                                                ),
                                          )
                                        : null,
                                  ),
                                  IconButton(
                                    key: const ValueKey(
                                      'table-plan-appearance',
                                    ),
                                    tooltip: 'table_plan_appearance'.tr,
                                    icon: const Icon(Icons.palette_outlined),
                                    onPressed: enabled
                                        ? () => showDialog<void>(
                                            context: context,
                                            builder: (_) =>
                                                TablePlanAppearanceDialog(
                                                  controller: c,
                                                ),
                                          )
                                        : null,
                                  ),
                                ],
                                selectedId: c.selectedTable.value,
                                onSelect: (id) => c.selectedTable.value = id,
                                onMove: c.move,
                                onResize: c.resize,
                                tableBuilder: (p) => byId[p.tableId] == null
                                    ? const SizedBox.shrink()
                                    : PlanTableCard(
                                        placement: p,
                                        table: byId[p.tableId]!,
                                        totals:
                                            totals[p.tableId] ??
                                            (
                                              guests: 0,
                                              amount: 0,
                                              pendingBills: 0,
                                              openedAt: null,
                                            ),
                                        now: now,
                                        currency: widget.sales.currency,
                                        status: widget.sales.tableStatus(
                                          byId[p.tableId]!,
                                        ),
                                        colors: colors is Map
                                            ? Map<String, dynamic>.from(colors)
                                            : const {},
                                      ),
                              ),
                            ),
                      if (large && layout != null && layout.tables.isNotEmpty)
                        Positioned(
                          left: 12,
                          right: 12,
                          bottom: 12,
                          child: Center(
                            child: _tableActionDock(
                              selection: showTableActions && selection != null
                                  ? (table: selectedTable, placement: selection)
                                  : null,
                              enabled: enabled,
                            ),
                          ),
                        ),
                      if (showCreate)
                        PositionedDirectional(
                          end: 12,
                          bottom: 12,
                          child: FloatingActionButton.extended(
                            key: const ValueKey('table-plan-create-table'),
                            heroTag: null,
                            onPressed: enabled && selected != null
                                ? () => createTable(selected.id)
                                : null,
                            icon: const Icon(Icons.add),
                            label: Text('table_create'.tr),
                          ),
                        ),
                    ],
                  ),
                ),
                if (large && c.unplaced.isNotEmpty && !c.resetRequested.value)
                  SizedBox(
                    height: 64,
                    child: Row(
                      children: [
                        Text(
                          '${'table_plan_unplaced'.tr} (${c.unplaced.length})',
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: c.unplaced.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, i) {
                              final table = c.unplaced[i];
                              return Center(
                                child: ActionChip(
                                  label: Text(tableLabel(table)),
                                  avatar: const Icon(Icons.add),
                                  onPressed: enabled
                                      ? () => c.place(table['id'] as String)
                                      : null,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      }),
    ),
  );
  Widget _notice(String text, {bool error = false}) => Text(
    text.tr,
    style: TextStyle(color: error ? Theme.of(context).colorScheme.error : null),
  );
}
