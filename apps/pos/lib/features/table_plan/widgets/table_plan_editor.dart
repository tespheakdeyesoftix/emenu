import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/dialog_action_bar.dart';
import '../../../helpers/helper.dart';
import '../../sales/sale/sale_service.dart';
import '../../sales/table/widgets/table_elapsed_clock.dart';
import '../table_plan_controller.dart';
import '../table_plan_models.dart';
import 'spatial_table_plan.dart';
import 'table_plan_canvas.dart';
import 'table_plan_controls.dart';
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
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TablePlanEditor(
        controller: controller,
        sales: sales,
        initialGroup: sales.tableGroupId.value,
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
    if (leaving || c.saving.value || c.loading.value) return;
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

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(leave());
    },
    child: Dialog.fullscreen(
      child: LayoutBuilder(
        builder: (context, box) => Obx(() {
          final large = box.maxWidth >= tablePlanBreakpoint;
          final enabled = c.canEdit && large && !leaving;
          final selected = c.selected.value;
          final layout = c.draft.value;
          final selection = layout?.tables
              .where((t) => t.tableId == c.selectedTable.value)
              .firstOrNull;
          final tables = c.activeTables;
          final byId = {
            for (final table in tables) table['id'] as String: table,
          };
          final totals = widget.sales.tableSaleTotals(tables);
          final colors = widget.sales.config['table_status_colors'];
          return Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              title: Text('table_plan_management'.tr),
              actions: [
                TextButton(
                  onPressed: !c.loading.value && !c.saving.value && !leaving
                      ? () => leave()
                      : null,
                  child: Text('cancel'.tr),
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
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  if (c.loading.value || c.saving.value)
                    const LinearProgressIndicator(),
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DropdownButton<String>(
                        key: const ValueKey('table-plan-group'),
                        value: selected?.id,
                        hint: Text('table_plan_group'.tr),
                        items: [
                          for (final group in c.groups)
                            DropdownMenuItem(
                              value: group.id,
                              child: Text(group.name),
                            ),
                        ],
                        onChanged:
                            !c.loading.value && !c.saving.value && !leaving
                            ? (id) {
                                if (id != null && id != selected?.id) {
                                  unawaited(leave(id));
                                }
                              }
                            : null,
                      ),
                      if (c.dirty) Chip(label: Text('table_plan_unsaved'.tr)),
                      if (selected != null)
                        Text('${tables.length} ${'tables'.tr}'),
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
                  if (large && layout != null)
                    TablePlanControls(
                      layout: layout,
                      enabled: enabled,
                      selection: selection,
                      onSize: c.canvasSize,
                      onResizeAll: () => showDialog<void>(
                        context: context,
                        builder: (_) => TablePlanBulkSizeDialog(controller: c),
                      ),
                      onShape: c.shape,
                      onAppearance: () => showDialog<void>(
                        context: context,
                        builder: (_) =>
                            TablePlanAppearanceDialog(controller: c),
                      ),
                    ),
                  if (selected != null && tables.isEmpty && !c.loading.value)
                    _notice('no_tables'),
                  Expanded(
                    child: !large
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
    ),
  );
  Widget _notice(String text, {bool error = false}) => Text(
    text.tr,
    style: TextStyle(color: error ? Theme.of(context).colorScheme.error : null),
  );
}
