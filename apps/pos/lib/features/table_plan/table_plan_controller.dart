import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../core/pos_api.dart';
import 'table_plan_geometry.dart';
import 'table_plan_models.dart';
import 'table_plan_service.dart';
import 'table_plan_image.dart';

class TablePlanController extends GetxController {
  TablePlanController(this.service);
  final TablePlanService service;
  final groups = <TablePlanGroup>[].obs;
  final tables = <Json>[].obs;
  final selected = Rxn<TablePlanGroup>();
  final draft = Rxn<TableLayout>();
  final conflict = Rxn<TablePlanGroup>();
  final selectedTable = RxnString();
  final loading = false.obs, saving = false.obs, editing = false.obs;
  final online = false.obs, supported = false.obs, readOnly = false.obs;
  final resetRequested = false.obs, conflicted = false.obs;
  final error = RxnString(), notice = RxnString();
  final pending = Rxn<TablePlanSave>();
  final uploadingImage = false.obs;
  final _images = <String, Future<Uint8List>>{};
  int get scopeVersion => _generation;
  TableLayout? _baseline;
  int _generation = 0;

  bool get canManageGroups =>
      editing.value &&
      online.value &&
      supported.value &&
      !readOnly.value &&
      !loading.value &&
      !saving.value &&
      !uploadingImage.value;
  bool get canEdit =>
      canManageGroups && selected.value != null && pending.value == null;
  bool get dirty =>
      selected.value != null &&
      (pending.value != null ||
          (resetRequested.value
              ? selected.value!.layout != null || selected.value!.unsupported
              : jsonEncode(draft.value?.toJson()) !=
                    jsonEncode(_baseline?.toJson())));
  List<Json> get activeTables =>
      tables.where((t) => t['group_id'] == selected.value?.id).toList();
  List<Json> get unplaced {
    final placed =
        draft.value?.tables.map((t) => t.tableId).toSet() ?? <String>{};
    return activeTables.where((t) => !placed.contains(t['id'])).toList();
  }

  void clearScope() {
    _generation++;
    _images.clear();
    uploadingImage.value = false;
    groups.clear();
    tables.clear();
    selected.value = null;
    draft.value = null;
    _baseline = null;
    pending.value = null;
    conflict.value = null;
    conflicted.value = false;
    resetRequested.value = false;
    error.value = notice.value = null;
    selectedTable.value = null;
    editing.value = loading.value = saving.value = false;
  }

  @override
  void onClose() {
    _generation++;
    super.onClose();
  }

  void _requireOnline() {
    if (!online.value) {
      throw const FormatException('table_plan_online_required');
    }
    if (!supported.value) throw const FormatException('table_plan_unavailable');
    if (readOnly.value) throw const FormatException('READ_ONLY');
  }

  String _error(Object value) => switch (value) {
    PosApiError(:final status, :final code) => switch (status) {
      401 => 'SIGN_IN_REQUIRED',
      403 => 'table_plan_access_denied',
      404 => 'table_plan_group_missing',
      402 => 'READ_ONLY',
      400 => 'table_plan_invalid',
      _ =>
        code == 'IDEMPOTENCY_CONFLICT'
            ? 'table_plan_idempotency_conflict'
            : 'table_plan_request_failed',
    },
    FormatException(:final message) => message,
    _ => 'table_plan_request_failed',
  };
  Future<void> refreshDisplay() async {
    if (editing.value || loading.value || !online.value || !supported.value) {
      return;
    }
    final generation = _generation;
    loading.value = true;
    try {
      final result = await service.groups();
      if (generation == _generation) {
        groups.assignAll(result);
        error.value = null;
      }
    } catch (e) {
      if (generation == _generation) error.value = _error(e);
    } finally {
      if (generation == _generation) loading.value = false;
    }
  }

  Future<bool> begin(String? groupId) async {
    if (editing.value || saving.value) return false;
    final generation = ++_generation;
    editing.value = true;
    loading.value = true;
    selected.value = null;
    draft.value = null;
    _baseline = null;
    pending.value = null;
    resetRequested.value = conflicted.value = false;
    error.value = notice.value = null;
    try {
      _requireOnline();
      final list = await service.groups();
      if (generation != _generation) return false;
      groups.assignAll(list);
      final target =
          list.where((g) => g.id == groupId).firstOrNull ?? list.firstOrNull;
      if (target == null) {
        selected.value = null;
        return true;
      }
      return await _load(target.id, generation);
    } catch (e) {
      if (generation == _generation) error.value = _error(e);
      return false;
    } finally {
      if (generation == _generation) loading.value = false;
    }
  }

  Future<bool> selectGroup(String id) async {
    if (dirty || loading.value || saving.value) return false;
    final generation = _generation;
    loading.value = true;
    error.value = null;
    try {
      _requireOnline();
      return await _load(id, generation);
    } catch (e) {
      if (generation == _generation) error.value = _error(e);
      return false;
    } finally {
      if (generation == _generation) loading.value = false;
    }
  }

  Future<String> createGroup(String name, String commandId) async {
    _requireOnline();
    if (!canManageGroups) throw const FormatException('table_plan_unavailable');
    final generation = _generation;
    loading.value = true;
    try {
      final group = await service.createGroup(name, commandId);
      if (generation != _generation) {
        throw const FormatException('WRONG_REGISTER_SESSION');
      }
      if (groups.every((existing) => existing.id != group.id)) {
        groups.add(group);
      }
      return group.id;
    } finally {
      if (generation == _generation) loading.value = false;
    }
  }

  Future<bool> reorderGroups(int from, int to) async {
    if (!canManageGroups || from == to) return false;
    final generation = _generation;
    final previous = groups.toList();
    final reordered = [...previous];
    reordered.insert(to, reordered.removeAt(from));
    loading.value = true;
    error.value = null;
    groups.assignAll(reordered);
    final ids = reordered.map((group) => group.id).toList();
    try {
      await service.reorderGroups(ids, const Uuid().v4());
      return generation == _generation;
    } catch (failure) {
      if (generation != _generation) return false;
      var latest = previous;
      try {
        latest = await service.groups();
      } catch (_) {
        // Keep the last known order if the group directory cannot be read.
      }
      if (generation != _generation) return false;
      groups.assignAll(latest);
      final persisted = listEquals(
        latest.map((group) => group.id).toList(),
        ids,
      );
      if (!persisted) {
        error.value =
            failure is PosApiError && failure.code == 'TABLE_GROUPS_CHANGED'
            ? 'TABLE_GROUPS_CHANGED'
            : 'table_group_reorder_failed';
      }
      return persisted;
    } finally {
      if (generation == _generation) loading.value = false;
    }
  }

  Future<void> createTable(
    String groupId,
    String number,
    TableAppearance appearance,
    String commandId,
  ) async {
    _requireOnline();
    if (!canEdit || !groups.any((group) => group.id == groupId)) {
      throw const FormatException('table_plan_group_missing');
    }
    final generation = _generation;
    final table = await service.createTable(
      groupId,
      number,
      appearance,
      commandId,
    );
    if (generation != _generation) {
      throw const FormatException('WRONG_REGISTER_SESSION');
    }
    _upsertTable(table);
  }

  Future<List<Json>> readDisabledTables() async {
    _requireOnline();
    final generation = _generation;
    try {
      final rows = await service.disabledTables();
      if (generation != _generation) {
        throw const FormatException('WRONG_REGISTER_SESSION');
      }
      return rows;
    } on PosApiError catch (error) {
      throw FormatException(_error(error));
    }
  }

  Future<void> enableTable(String id) async {
    _requireOnline();
    if (!canEdit) throw const FormatException('table_plan_unavailable');
    final generation = _generation;
    final table = await service.enableTable(id, const Uuid().v4());
    if (generation != _generation) {
      throw const FormatException('WRONG_REGISTER_SESSION');
    }
    _upsertTable(table);
  }

  void _upsertTable(Json table) {
    final index = tables.indexWhere((row) => row['id'] == table['id']);
    if (index == -1) {
      tables.add(table);
    } else {
      tables[index] = table;
    }
  }

  Future<Json> editTable({
    required String id,
    required String groupId,
    required String code,
    required TableAppearance appearance,
    required String commandId,
  }) async {
    _requireOnline();
    if (!canEdit || !activeTables.any((table) => table['id'] == id)) {
      throw const FormatException('table_plan_unavailable');
    }
    final generation = _generation;
    final result = await service.editTable(id, {
      'group_id': groupId,
      'code': code,
      'shape': appearance.shape.wireName,
      'background_color': appearance.color,
      'layout_revision': selected.value!.revision,
    }, commandId);
    if (generation != _generation) {
      throw const FormatException('WRONG_REGISTER_SESSION');
    }
    final table = jsonObject(result['table']);
    _applyTableChange(id, result, table: table, appearance: appearance);
    return table;
  }

  Future<({TableRemovalMode mode, bool linked})> checkTableRemoval(
    String id,
    bool preserveLocal,
  ) async {
    _requireOnline();
    final result = await service.tableRemoval(id);
    final remoteMode = TableRemovalMode.values.byName(result['mode'] as String);
    return (
      mode: preserveLocal ? TableRemovalMode.disable : remoteMode,
      linked:
          preserveLocal || result['linked'] == 1 || result['linked'] == true,
    );
  }

  Future<void> removeTable(
    String id,
    TableRemovalMode mode,
    bool preserveLocal,
  ) async {
    _requireOnline();
    if (!canEdit || !activeTables.any((table) => table['id'] == id)) {
      throw const FormatException('table_plan_unavailable');
    }
    final generation = _generation;
    final result = await service.removeTable(
      id,
      mode,
      preserveLocal,
      const Uuid().v4(),
    );
    if (generation != _generation) {
      throw const FormatException('WRONG_REGISTER_SESSION');
    }
    _applyTableChange(id, result);
  }

  void _applyTableChange(
    String id,
    Json result, {
    Json? table,
    TableAppearance? appearance,
  }) {
    final group = TablePlanGroup.fromJson(jsonObject(result['group']));
    final index = tables.indexWhere((row) => row['id'] == id);
    if (table == null) {
      tables.removeWhere((row) => row['id'] == id);
    } else if (index >= 0) {
      tables[index] = {...tables[index], ...table};
    }
    final groupIndex = groups.indexWhere((entry) => entry.id == group.id);
    if (groupIndex >= 0) groups[groupIndex] = group;
    final remainsInGroup = table?['group_id'] == group.id;

    TableLayout? updateLayout(TableLayout? layout) => layout?.copyWith(
      tables: [
        for (final placement in layout.tables)
          if (placement.tableId != id)
            placement
          else if (remainsInGroup && appearance != null)
            _withAppearance(placement, appearance, layout),
      ],
    );

    if (selected.value?.id == group.id &&
        selected.value?.revision == result['previous_revision']) {
      selected.value = group;
    }
    _baseline = updateLayout(_baseline);
    draft.value = updateLayout(draft.value);
    if (!remainsInGroup) selectedTable.value = null;
  }

  TablePlacement _withAppearance(
    TablePlacement placement,
    TableAppearance appearance,
    TableLayout layout,
  ) => shapeTable(placement, appearance.shape, layout).copyWith(
    backgroundColor: appearance.color,
    clearColor: appearance.color == null,
  );

  Future<bool> _load(String id, int generation) async {
    final group = await service.group(id);
    final rows = await service.tables();
    if (generation != _generation) return false;
    tables.assignAll(rows);
    _accept(group);
    return true;
  }

  void _accept(TablePlanGroup group) {
    selected.value = group;
    final active = activeTables.map((t) => t['id'] as String).toSet();
    final saved = group.layout;
    _baseline = saved == null
        ? _initialLayoutWithAppearance(active)
        : saved.copyWith(
            tables: saved.tables.where((p) => active.contains(p.tableId)),
          );
    draft.value = _baseline;
    final stale =
        saved != null && saved.tables.length != _baseline!.tables.length;
    notice.value = group.unsupported
        ? 'table_plan_unsupported'
        : stale
        ? 'table_plan_tables_changed'
        : null;
    resetRequested.value = false;
    pending.value = null;
    conflict.value = null;
    conflicted.value = false;
    selectedTable.value = null;
    error.value = null;
    final index = groups.indexWhere((g) => g.id == group.id);
    if (index >= 0) groups[index] = group;
  }

  TableLayout _initialLayoutWithAppearance(Set<String> ids) {
    final layout = initialTableLayout(ids);
    final appearance = {
      for (final table in activeTables)
        if (table['layout_appearance'] != null)
          table['id']: tableAppearanceFromRow(table),
    };
    return layout.copyWith(
      tables: [
        for (final placement in layout.tables)
          if (appearance[placement.tableId] case final appearance?)
            _withAppearance(placement, appearance, layout)
          else
            placement,
      ],
    );
  }

  void discard() {
    // Explicit discard is also the operator's choice to abandon an uncertain retry.
    pending.value = null;
    draft.value = _baseline;
    resetRequested.value = false;
    conflict.value = null;
    conflicted.value = false;
    error.value = notice.value = null;
  }

  void finish() {
    _generation++;
    uploadingImage.value = false;
    discard();
    loading.value = saving.value = false;
    editing.value = false;
  }

  void updatePlacement(TablePlacement placement) {
    if (!canEdit || draft.value == null) return;
    final next = draft.value!.copyWith(
      tables: [
        for (final table in draft.value!.tables)
          table.tableId == placement.tableId ? placement : table,
      ],
    );
    next.validate();
    draft.value = next;
  }

  void move(String id, Offset screenDelta, double scale) {
    final table = draft.value?.tables.where((t) => t.tableId == id).firstOrNull;
    if (table != null) {
      updatePlacement(
        moveTable(table, tablePlanDelta(screenDelta, scale), draft.value!),
      );
    }
  }

  void resize(String id, Offset screenDelta, double scale) {
    final table = draft.value?.tables.where((t) => t.tableId == id).firstOrNull;
    if (table != null) {
      updatePlacement(
        resizeTable(table, tablePlanDelta(screenDelta, scale), draft.value!),
      );
    }
  }

  bool canvasSize(double width, double height) {
    if (!canEdit || draft.value == null) return false;
    final next = draft.value!.copyWith(width: width, height: height);
    try {
      next.validate();
      draft.value = next;
      error.value = null;
      return true;
    } on FormatException {
      return false;
    }
  }

  void setBackground(TablePlanBackground background) {
    if (!canEdit || draft.value == null) return;
    draft.value = draft.value!.copyWith(
      background: background,
      clearImage: true,
    );
  }

  void removeImage() {
    if (!canEdit || draft.value == null) return;
    draft.value = draft.value!.copyWith(clearImage: true);
  }

  Future<Uint8List> imageData(String groupId, TablePlanImage image) {
    final key = '$groupId/${image.id}';
    if (_images[key] case final cached?) return cached;
    final generation = _generation;
    if (_images.length >= 8) _images.remove(_images.keys.first);
    final future = service.image(groupId, image).then((bytes) {
      if (generation != _generation) {
        throw const FormatException('WRONG_REGISTER_SESSION');
      }
      return bytes;
    });
    _images[key] = future;
    future.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {
        if (identical(_images[key], future)) _images.remove(key);
      },
    );
    return future;
  }

  Future<void> uploadImage(PreparedFloorPlanImage image) async {
    if (!canEdit || draft.value == null) return;
    final generation = _generation;
    final group = selected.value!.id;
    uploadingImage.value = true;
    try {
      _requireOnline();
      final saved = await service.uploadImage(group, image);
      if (generation != _generation ||
          selected.value?.id != group ||
          !editing.value) {
        return;
      }
      _requireOnline();
      if (_images.length >= 8) _images.remove(_images.keys.first);
      _images['$group/${saved.id}'] = Future.value(image.bytes);
      draft.value = draft.value!.copyWith(
        image: saved,
        background: TablePlanBackground.plain,
      );
    } finally {
      if (generation == _generation) uploadingImage.value = false;
    }
  }

  void setTableColor(String? color, {required bool all}) {
    if (!canEdit || draft.value == null) return;
    final normalized = tablePlanColor(color);
    draft.value = draft.value!.copyWith(
      tables: [
        for (final table in draft.value!.tables)
          if (all || table.tableId == selectedTable.value)
            table.copyWith(
              backgroundColor: normalized,
              clearColor: normalized == null,
            )
          else
            table,
      ],
    );
  }

  void reset() {
    if (!canEdit) return;
    draft.value = null;
    resetRequested.value = true;
    selectedTable.value = null;
  }

  bool resizeAll(double width, double height) {
    final layout = draft.value;
    if (!canEdit || layout == null || layout.tables.isEmpty) return false;
    if (!width.isFinite ||
        !height.isFinite ||
        width < tablePlanMinWidth ||
        height < tablePlanMinHeight ||
        width > layout.width ||
        height > layout.height) {
      error.value = 'table_plan_bulk_invalid';
      return false;
    }
    final next = layout.copyWith(
      tables: [
        for (final table in layout.tables)
          table.copyWith(
            width: width,
            height: height,
            x: table.x.clamp(0, layout.width - width),
            y: table.y.clamp(0, layout.height - height),
            shape: table.shape == TablePlanShape.circle && width != height
                ? TablePlanShape.oval
                : table.shape,
          ),
      ],
    );
    next.validate();
    draft.value = next;
    error.value = null;
    return true;
  }

  void place(String id) {
    if (!canEdit || !unplaced.any((t) => t['id'] == id)) return;
    final layout = draft.value ?? initialTableLayout(const []);
    if (layout.tables.length >= 500) {
      error.value = 'table_plan_limit';
      return;
    }
    final table = TablePlacement(
      tableId: id,
      x: 24,
      y: 24,
      width: 200,
      height: 160,
    );
    final expanded = layout.copyWith(
      width: layout.width < 224 ? 224 : layout.width,
      height: layout.height < 184 ? 184 : layout.height,
    );
    final row = activeTables.singleWhere((t) => t['id'] == id);
    draft.value = expanded.copyWith(
      tables: [
        ...layout.tables,
        _withAppearance(table, tableAppearanceFromRow(row), expanded),
      ],
    );
    resetRequested.value = false;
    selectedTable.value = id;
  }

  Future<bool> save({bool allowUnplaced = false}) async {
    if (saving.value ||
        uploadingImage.value ||
        loading.value ||
        selected.value == null ||
        conflicted.value ||
        (!dirty && !(selected.value!.layout == null && draft.value != null))) {
      return false;
    }
    final generation = _generation;
    saving.value = true;
    error.value = null;
    notice.value = null;
    try {
      _requireOnline();
      if (pending.value == null) {
        final rows = await service.tables();
        if (generation != _generation) return false;
        // Connectivity or subscription access can change while refreshing tables.
        _requireOnline();
        final before = activeTables.map((t) => t['id']).toSet();
        tables.assignAll(rows);
        final after = activeTables.map((t) => t['id']).toSet();
        if (before.length != after.length || !before.containsAll(after)) {
          draft.value = draft.value?.copyWith(
            tables: draft.value!.tables.where((p) => after.contains(p.tableId)),
          );
          notice.value = 'table_plan_tables_changed';
          return false;
        }
        if (!resetRequested.value && unplaced.isNotEmpty && !allowUnplaced) {
          notice.value = 'table_plan_unplaced_confirm';
          return false;
        }
        pending.value = TablePlanSave(
          groupId: selected.value!.id,
          key: const Uuid().v4(),
          revision: selected.value!.revision,
          layout: resetRequested.value ? null : draft.value,
        );
      }
      final saved = await service.save(pending.value!);
      if (generation != _generation) return false;
      _accept(saved);
      notice.value = 'table_plan_saved';
      return true;
    } catch (e) {
      if (generation != _generation) return false;
      if (e is PosApiError &&
          e.status == 409 &&
          const ['TABLE_LAYOUT_CONFLICT', 'STATE_CONFLICT'].contains(e.code)) {
        pending.value = null;
        conflicted.value = true;
        error.value = 'table_plan_conflict';
        try {
          final latest = await service.group(selected.value!.id);
          if (generation == _generation) conflict.value = latest;
        } catch (_) {
          /* The draft remains available; reload can be retried. */
        }
      } else {
        // A lost response can have committed. Freeze edits until explicit retry/discard.
        final uncertain = e is! PosApiError || e.status == 0 || e.status >= 500;
        if (!uncertain) pending.value = null;
        error.value = _error(e);
      }
      return false;
    } finally {
      if (generation == _generation) saving.value = false;
    }
  }

  Future<void> resolveConflict({required bool keepDraft}) async {
    if (saving.value || loading.value || !conflicted.value) return;
    final generation = _generation;
    loading.value = true;
    try {
      _requireOnline();
      final latest = await service.group(selected.value!.id);
      final rows = await service.tables();
      if (generation != _generation) return;
      final kept = draft.value;
      final reset = resetRequested.value;
      tables.assignAll(rows);
      _accept(latest);
      if (keepDraft) {
        final ids = activeTables.map((t) => t['id']).toSet();
        draft.value = kept?.copyWith(
          tables: kept.tables.where((t) => ids.contains(t.tableId)),
        );
        resetRequested.value = reset;
        notice.value = 'table_plan_reconciled';
      }
    } catch (e) {
      if (generation == _generation) error.value = _error(e);
    } finally {
      if (generation == _generation) loading.value = false;
    }
  }
}
