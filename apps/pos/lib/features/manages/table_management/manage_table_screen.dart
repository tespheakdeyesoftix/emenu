import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../shared/seating_labels.dart';
import '../../../core/pos_api.dart';
import '../../../helpers/helper.dart';
import '../../../shared/empty_state_widget.dart';
import '../../../ui/shared_widgets.dart';
import '../../register/register_controller.dart';
import '../../sales/table/widgets/table_status_label.dart'
    show tableStatusForeground;
import '../../table_plan/table_plan_controller.dart';
import '../../table_plan/table_plan_models.dart';
import '../../table_plan/widgets/table_plan_group_chips.dart';
import 'table_management_actions.dart';

enum _TableAction { edit, delete }

class ManageTableScreen extends StatefulWidget {
  const ManageTableScreen({
    super.key,
    required this.register,
    required this.controller,
  });

  final RegisterController register;
  final TablePlanController controller;

  static bool canOpen(RegisterController register) =>
      register.canManageProducts &&
      register.canAccessSettings &&
      register.installation.value != null &&
      register.tableMode != 'disabled' &&
      (register.context['capabilities'] as Map?)?['table_layout_config'] ==
          true;

  @override
  State<ManageTableScreen> createState() => _ManageTableScreenState();
}

class _ManageTableScreenState extends State<ManageTableScreen> {
  TablePlanController get plan => widget.controller;
  late final _setup = widget.register.installation.value;
  late final _actor = widget.register.operator.value?.id;
  late final _actions = TableManagementActions(plan, widget.register);
  final _groupScroll = ScrollController();
  bool _changing = false;
  bool _started = false;
  bool _showDisabled = false;
  List<Json> _disabledTables = const [];

  bool get _allowed =>
      ManageTableScreen.canOpen(widget.register) &&
      widget.register.installation.value == _setup &&
      widget.register.operator.value?.id == _actor;

  bool get _busy => _changing || plan.loading.value || plan.saving.value;

  bool get _canRestore =>
      _allowed &&
      (widget.register.context['capabilities']
              as Map?)?['table_reactivation'] ==
          true;

  @override
  void initState() {
    super.initState();
    if (_allowed && !plan.editing.value) {
      _started = true;
      unawaited(plan.begin(widget.register.tableGroupId.value));
    }
  }

  @override
  void dispose() {
    _groupScroll.dispose();
    if (_started) plan.finish();
    super.dispose();
  }

  Future<void> _refresh() => _change(() async {
    final group = plan.selected.value?.id;
    plan.finish();
    final loaded = await plan.begin(group);
    if (loaded && mounted && _showDisabled && _canRestore) {
      await _loadDisabledTables();
    }
  });

  Future<void> _loadDisabledTables() async {
    final rows = await plan.readDisabledTables();
    if (mounted && _canRestore) setState(() => _disabledTables = rows);
  }

  Future<void> _selectTableView(bool disabled) async {
    if (_busy || !_canRestore || disabled == _showDisabled) return;
    setState(() => _showDisabled = disabled);
    plan.error.value = null;
    if (disabled) await _change(_loadDisabledTables);
  }

  Future<void> _change(Future<void> Function() action) async {
    if (!_allowed || _busy) return;
    setState(() => _changing = true);
    plan.error.value = null;
    try {
      await action();
    } on FormatException catch (error) {
      if (mounted && _allowed) plan.error.value = error.message;
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  Future<void> _createGroup() => _change(() async {
    final id = await _actions.createGroup(context);
    if (id == null || !mounted || !_allowed || !await plan.selectGroup(id)) {
      return;
    }
    await WidgetsBinding.instance.endOfFrame;
    if (mounted && _groupScroll.hasClients) {
      unawaited(
        _groupScroll.animateTo(
          _groupScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        ),
      );
    }
  });

  Future<void> _edit(Json table) => _change(() async {
    final placement = plan.draft.value?.tables
        .where((item) => item.tableId == table['id'])
        .firstOrNull;
    await _actions.editTable(
      context,
      table,
      placement == null
          ? tableAppearanceFromRow(table)
          : (shape: placement.shape, color: placement.backgroundColor),
    );
  });

  Future<void> _remove(Json table) => _change(() async {
    await _actions.removeTable(context, table);
  });

  Future<void> _enable(Json table) => _change(() async {
    final id = table['id'] as String;
    await _actions.enableTable(context, id);
    if (mounted && _allowed) {
      setState(() {
        _disabledTables = _disabledTables
            .where((row) => row['id'] != id)
            .toList();
      });
    }
  });

  @override
  Widget build(BuildContext context) => Obx(() {
    final allowed = _allowed && _started;
    final capabilities = widget.register.context['capabilities'] as Map?;
    final canGroup = allowed && capabilities?['table_group_management'] == true;
    final canCreate = allowed && capabilities?['table_creation'] == true;
    final canManage = allowed && capabilities?['table_management'] == true;
    final canRestore = canManage && _canRestore;
    final showDisabled = canRestore && _showDisabled;
    final groupId = plan.selected.value?.id;
    final canEdit = plan.canEdit && !_busy;
    final online = plan.online.value;
    return PopScope(
      canPop: !_changing,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.seatingText('manage_tables')),
          actions: [
            if (canGroup)
              IconButton(
                tooltip: context.seatingText('table_group_add'),
                icon: const Icon(Icons.create_new_folder_outlined),
                onPressed: plan.canManageGroups && !_busy ? _createGroup : null,
              ),
            if (allowed)
              IconButton(
                tooltip: 'refresh'.tr,
                icon: const Icon(Icons.refresh_rounded),
                onPressed: online && !_busy ? _refresh : null,
              ),
          ],
        ),
        floatingActionButton: canCreate && !showDisabled && groupId != null
            ? FloatingActionButton.extended(
                onPressed: canEdit
                    ? () =>
                          _change(() => _actions.createTable(context, groupId))
                    : null,
                icon: const Icon(Icons.add_rounded),
                label: Text(context.seatingText('table_create')),
              )
            : null,
        body: !allowed
            ? Center(child: Text('PERMISSION_DENIED'.tr))
            : SafeArea(
                top: false,
                child: LayoutBuilder(
                  builder: (context, constraints) => Obx(() {
                    final groups = plan.groups.toList();
                    final rows = showDisabled
                        ? _disabledTables
                        : plan.tables.toList();
                    final counts = <String, int>{};
                    for (final table in rows) {
                      if (table['group_id'] case final String id) {
                        counts.update(
                          id,
                          (count) => count + 1,
                          ifAbsent: () => 1,
                        );
                      }
                    }
                    final selected = plan.selected.value?.id;
                    final select = online && !_busy
                        ? (String id) {
                            if (id != selected) unawaited(plan.selectGroup(id));
                          }
                        : null;
                    final list = Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        if (canRestore)
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: SegmentedButton<bool>(
                              showSelectedIcon: false,
                              segments: [
                                ButtonSegment(
                                  value: false,
                                  label: Text(context.seatingText('manage_tables_active')),
                                ),
                                ButtonSegment(
                                  value: true,
                                  label: Text(context.seatingText('manage_tables_disabled')),
                                ),
                              ],
                              selected: {showDisabled},
                              onSelectionChanged: _busy
                                  ? null
                                  : (values) => _selectTableView(values.single),
                            ),
                          ),
                        Expanded(
                          child: _tableList(
                            context,
                            tables: rows
                                .where((row) => row['group_id'] == selected)
                                .toList(),
                            showDisabled: showDisabled,
                            canManage: canManage,
                            canEdit: canEdit,
                          ),
                        ),
                      ],
                    );
                    final wide = constraints.maxWidth >= 900;
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1400),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: wide && groups.isNotEmpty
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 16,
                                  children: [
                                    SizedBox(
                                      width: 248,
                                      child: _TableGroupSidebar(
                                        groups: groups,
                                        counts: counts,
                                        selected: selected,
                                        onSelect: select,
                                      ),
                                    ),
                                    Expanded(child: list),
                                  ],
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 8,
                                  children: [
                                    if (groups.isNotEmpty)
                                      TablePlanGroupChips(
                                        groups: groups,
                                        counts: counts,
                                        selectedId: selected,
                                        onSelect: select,
                                        showManagement: false,
                                        onAdd: null,
                                        onReorder: null,
                                        scrollController: _groupScroll,
                                      ),
                                    Expanded(child: list),
                                  ],
                                ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
      ),
    );
  });

  Widget _tableList(
    BuildContext context, {
    required List<Json> tables,
    required bool showDisabled,
    required bool canManage,
    required bool canEdit,
  }) {
    final loading = plan.loading.value || (showDisabled && _changing);
    final failure = plan.error.value;
    final error = failure == 'table_plan_request_failed'
        ? 'manage_tables_load_failed'
        : failure ?? (!plan.online.value ? 'table_plan_online_required' : null);
    final colors = Theme.of(context).colorScheme;
    final placements = {
      if (!showDisabled)
        for (final placement in plan.draft.value?.tables ?? <TablePlacement>[])
          placement.tableId: placement,
    };
    return CustomScrollView(
      slivers: [
        if (error != null)
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 12),
            sliver: SliverToBoxAdapter(child: RegisterNotice(error)),
          ),
        if (loading) const SliverToBoxAdapter(child: LinearProgressIndicator()),
        if (tables.isEmpty && !loading && error == null)
          SliverToBoxAdapter(
            child: EmptyStateWidget(
              icon: Icons.table_restaurant_outlined,
              title:
                  context.seatingText(showDisabled
                          ? 'manage_tables_no_disabled'
                          : plan.groups.isEmpty
                          ? 'table_plan_no_groups'
                          : 'no_tables'),
            ),
          ),
        if (tables.isNotEmpty)
          DecoratedSliver(
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(18),
            ),
            sliver: SliverList.separated(
              itemCount: tables.length,
              separatorBuilder: (_, _) => const Divider(height: 1, indent: 60),
              itemBuilder: (_, index) {
                final table = tables[index];
                final name = tableLabel(table);
                final number = table['code'] as String? ?? name;
                final placement = placements[table['id']];
                final hex = placement == null
                    ? tableAppearanceFromRow(table).color
                    : placement.backgroundColor;
                final color = hex == null
                    ? null
                    : Color(
                        0xff000000 | int.parse(hex.substring(1), radix: 16),
                      );
                final ink = color == null ? null : tableStatusForeground(color);
                final tile = ListTile(
                  key: ValueKey('manage-table-${table['id']}'),
                  leading: const Icon(Icons.table_restaurant_outlined),
                  textColor: ink,
                  iconColor: ink,
                  title: Text(
                    number,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: name == number ? null : Text(name),
                  onTap: !showDisabled && canManage && canEdit
                      ? () => _edit(table)
                      : null,
                  trailing: showDisabled
                      ? TextButton(
                          onPressed: canEdit ? () => _enable(table) : null,
                          style: TextButton.styleFrom(foregroundColor: ink),
                          child: Text('table_reenable'.tr),
                        )
                      : canManage
                      ? PopupMenuButton<_TableAction>(
                          enabled: canEdit,
                          iconColor: ink,
                          onSelected: (action) => switch (action) {
                            _TableAction.edit => _edit(table),
                            _TableAction.delete => _remove(table),
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: _TableAction.edit,
                              child: Text(context.seatingText('table_edit')),
                            ),
                            PopupMenuItem(
                              value: _TableAction.delete,
                              child: Text(context.seatingText('table_delete')),
                            ),
                          ],
                        )
                      : null,
                );
                if (color == null) return tile;
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    1,
                    index == 0 ? 1 : 0,
                    1,
                    index == tables.length - 1 ? 1 : 0,
                  ),
                  child: Material(
                    color: color,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(index == 0 ? 17 : 0),
                      bottom: Radius.circular(
                        index == tables.length - 1 ? 17 : 0,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: tile,
                  ),
                );
              },
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 88)),
      ],
    );
  }
}

class _TableGroupSidebar extends StatelessWidget {
  const _TableGroupSidebar({
    required this.groups,
    required this.counts,
    required this.selected,
    required this.onSelect,
  });

  final List<TablePlanGroup> groups;
  final Map<String, int> counts;
  final String? selected;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(
      key: const ValueKey('manage-table-group-sidebar'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListView(
        shrinkWrap: true,
        primary: false,
        padding: const EdgeInsets.all(8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Text(
              context.seatingText('table_management_groups'),
              style: theme.textTheme.titleMedium,
            ),
          ),
          for (final group in groups)
            ListTile(
              dense: true,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              selected: group.id == selected,
              selectedColor: theme.colorScheme.onSecondaryContainer,
              selectedTileColor: theme.colorScheme.secondaryContainer,
              title: Text(
                group.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text('${counts[group.id] ?? 0}'),
              onTap: onSelect == null ? null : () => onSelect!(group.id),
            ),
        ],
      ),
    );
  }
}
