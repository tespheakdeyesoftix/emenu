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
      if (encoded == null)
        throw const PosApiError(404, 'NOT_FOUND', 'Image missing');
      return {'image': encoded};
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
      return {'table_groups': groupRows, 'has_more': false};
    }
    if (path == '/tables') return {'tables': tableRows, 'has_more': false};
    final id = Uri.decodeComponent(path.split('/')[2]);
    return groupRows.singleWhere((g) => g['id'] == id);
  }

  TablePlanController controller() => TablePlanController(service)
    ..online.value = true
    ..supported.value = true;
}
