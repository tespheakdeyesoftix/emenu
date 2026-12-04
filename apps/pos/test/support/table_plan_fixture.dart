import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/table_plan/table_plan_controller.dart';
import 'package:emenu_pos/features/table_plan/table_plan_models.dart';
import 'package:emenu_pos/features/table_plan/table_plan_service.dart';

TableLayout planLayout() => TableLayout(
  width: 1200,
  height: 800,
  tables: [
    const TablePlacement(tableId: 't1', x: 40, y: 60, width: 200, height: 160),
  ],
);
Json planGroup(String id, {TableLayout? layout, int revision = 0}) => {
  'id': id,
  'name': id == 'main' ? 'Main' : 'Empty group',
  'branch_id': 'branch',
  'table_layout_revision': revision,
  'table_layout_config': layout?.toJson(),
};
Json planTable(String id, {String group = 'main'}) => {
  'id': id,
  'code': id.toUpperCase(),
  'label': id.toUpperCase(),
  'group_id': group,
  'group_name': 'Main',
  'is_active': 1,
};

class MemoryTablePlanApi {
  MemoryTablePlanApi({bool saved = true}) {
    groupRows = [
      planGroup('main', layout: saved ? planLayout() : null),
      planGroup('empty'),
    ];
  }
  late List<Json> groupRows;
  List<Json> tableRows = [planTable('t1')];
  final tableCreates = <({String key, Json body})>[];
  final groupOrders = <List<String>>[];
  final linkedTables = <String>{};
  final tableRemovals = <({String id, String mode})>[];
  final tableReactivations = <String>[];
  final writes = <({String key, Json body})>[];
  Object? readError, saveError;
  Completer<void>? saving;
  Completer<void>? uploading;
  Object? uploadError;
  final images = <String, String>{};
  int imageReads = 0;
  late final service = TablePlanService(request);
  Future<Json> request(
    String path, {
    String method = 'GET',
    Json? body,
    String? commandId,
    Map<String, String>? query,
  }) async {
    if (path == '/tables/disabled') {
      return {
        'tables': tableRows.where((row) => row['is_active'] == 0).toList(),
        'has_more': false,
      };
    }
    if (path.startsWith('/tables/')) {
      final id = path.split('/')[2];
      final tableIndex = tableRows.indexWhere((row) => row['id'] == id);
      final table = tableRows[tableIndex];
      if (method == 'POST' && path.endsWith('/enable')) {
        tableReactivations.add(id);
        return tableRows[tableIndex] = {...table, 'is_active': 1};
      }
      final linked = linkedTables.contains(id);
      if (method == 'GET') {
        return {'mode': linked ? 'disable' : 'delete', 'linked': linked};
      }
      final groupIndex = groupRows.indexWhere(
        (row) => row['id'] == table['group_id'],
      );
      final original = groupRows[groupIndex];
      final revision = original['table_layout_revision'] as int;
      final layout = TablePlanGroup.fromJson(original).layout;
      final deleting = method == 'DELETE';
      final mode = body!['mode'] as String?;
      if (deleting) tableRemovals.add((id: id, mode: mode!));
      final updated = {
        ...table,
        if (!deleting) ...{
          'code': body['code'],
          'label': body['code'],
          'group_id': body['group_id'],
          'layout_appearance': {
            'shape': body['shape'],
            'background_color': body['background_color'],
          },
        },
      };
      tableRows = [
        for (final row in tableRows)
          if (row['id'] != id)
            row
          else if (!deleting)
            updated
          else if (mode == 'disable')
            {...row, 'is_active': 0},
      ];
      final group = groupRows[groupIndex] = {
        ...original,
        'table_layout_revision': revision + 1,
        if (deleting && layout != null)
          'table_layout_config': layout
              .copyWith(tables: layout.tables.where((p) => p.tableId != id))
              .toJson(),
      };
      return {
        'group': group,
        'previous_revision': revision,
        if (deleting) 'mode': mode else 'table': updated,
      };
    }
    if (path.contains('/layout/images')) {
      final group = path.split('/')[2];
      if (method == 'POST') {
        if (uploading != null) await uploading!.future;
        if (uploadError != null) throw uploadError!;
        final bytes = base64Decode(body!['image']);
        final id = sha256.convert(bytes).toString();
        images['$group/$id'] = body['image'];
        final view = bytes.buffer.asByteData();
        return {
          'id': id,
          'width': view.getUint32(16),
          'height': view.getUint32(20),
        };
      }
      imageReads++;
      if (readError != null) throw readError!;
      final encoded = images['$group/${path.split('/').last}'];
      if (encoded == null) {
        throw const PosApiError(404, 'NOT_FOUND', 'Image missing');
      }
      return {'image': encoded};
    }
    if (path == '/table-groups/order' && method == 'PUT') {
      final ids = (body!['group_ids'] as List).cast<String>();
      groupOrders.add(ids);
      groupRows = [
        for (final id in ids) groupRows.singleWhere((row) => row['id'] == id),
      ];
      return {'ok': true};
    }
    if (method == 'PUT') {
      writes.add((key: commandId!, body: body!));
      if (saving != null) await saving!.future;
      if (saveError != null) throw saveError!;
      final id = Uri.decodeComponent(path.split('/')[2]);
      final index = groupRows.indexWhere((g) => g['id'] == id);
      groupRows[index] = {
        ...groupRows[index],
        'table_layout_config': body['table_layout_config'],
        'table_layout_revision': (body['revision'] as int) + 1,
      };
      return groupRows[index];
    }
    if (readError != null) throw readError!;
    if (path == '/table-groups') {
      if (method == 'POST') {
        final name = body!['name'] as String;
        if (groupRows.any((row) => row['name'] == name)) {
          throw const PosApiError(
            409,
            'TABLE_GROUP_NAME_EXISTS',
            'Duplicate group',
          );
        }
        final group = {...planGroup('added-${groupRows.length}'), 'name': name};
        groupRows = [...groupRows, group];
        return group;
      }
      return {'table_groups': groupRows, 'has_more': false};
    }
    if (path == '/tables' && method == 'POST') {
      final code = body!['code'] as String;
      final group = body['group_id'] as String;
      tableCreates.add((key: commandId!, body: body));
      if (tableRows.any((row) => row['code'] == code)) {
        throw const PosApiError(409, 'TABLE_NUMBER_EXISTS', 'Duplicate table');
      }
      final row = {
        ...planTable(code, group: group),
        'layout_appearance': {
          'shape': body['shape'],
          'background_color': body['background_color'],
        },
      };
      tableRows = [...tableRows, row];
      return row;
    }
    if (path == '/tables') {
      return {
        'tables': tableRows.where((row) => row['is_active'] != 0).toList(),
        'has_more': false,
      };
    }
    final id = Uri.decodeComponent(path.split('/')[2]);
    return groupRows.singleWhere((g) => g['id'] == id);
  }

  TablePlanController controller() => TablePlanController(service)
    ..online.value = true
    ..supported.value = true;
}
