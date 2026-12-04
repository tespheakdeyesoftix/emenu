import 'dart:convert';
import 'dart:typed_data';

import '../../core/pos_api.dart';
import '../sales/sales_register.dart';
import 'table_plan_models.dart';
import 'table_plan_image.dart';

typedef TablePlanRequest = Future<Json> Function(
  String path, {
  String method,
  Json? body,
  String? commandId,
  Map<String, String>? query,
});

class TablePlanService {
  TablePlanService(this.request);
  final TablePlanRequest request;

  /// Layouts always use the profile-bound cloud session, including on paired tills.
  factory TablePlanService.forRegister(
    SalesRegister register, {
    PosApi Function(String)? apiFactory,
  }) =>
      TablePlanService((path, {method = 'GET', body, commandId, query}) async {
        final actor = register.operator.value;
        final setup = register.installation.value;
        if (actor == null || setup == null || actor.accessRevoked) {
          throw const FormatException('SIGN_IN_REQUIRED');
        }
        final api = (apiFactory ?? PosApi.new)(setup.apiOrigin);
        try {
          final result = await register.access.withSession(
            api,
            actor.id,
            (token) => api.request(
              path,
              token: token,
              method: method,
              body: body,
              commandId: commandId,
              query: query,
            ),
            profileId: setup.profileId,
          );
          if (register.installation.value != setup ||
              register.operator.value?.id != actor.id) {
            throw const FormatException('WRONG_REGISTER_SESSION');
          }
          return result;
        } finally {
          api.close();
        }
      });

  Future<List<Json>> _pages(String path, String collection) async {
    final rows = <Json>[];
    for (var page = 1; ; page++) {
      final result = await request(
        path,
        query: {'page': '$page', 'page_size': '100'},
      );
      rows.addAll(jsonRows(result[collection]));
      if (result['has_more'] != true) return rows;
    }
  }

  Future<TablePlanImage> uploadImage(
    String groupId,
    PreparedFloorPlanImage image,
  ) async => TablePlanImage.fromJson(
    await request(
      '/table-groups/${Uri.encodeComponent(groupId)}/layout/images',
      method: 'POST',
      body: {'image': base64Encode(image.bytes)},
    ),
  );

  Future<Uint8List> image(String groupId, TablePlanImage image) async {
    final response = await request(
      '/table-groups/${Uri.encodeComponent(groupId)}/layout/images/${image.id}',
    );
    final encoded = response['image'];
    if (encoded is! String || encoded.length > 2796204) {
      throw const FormatException('table_plan_image_load_error');
    }
    final bytes = base64Decode(encoded);
    if (bytes.length > floorPlanUploadBytes) {
      throw const FormatException('table_plan_image_load_error');
    }
    return bytes;
  }

  Future<List<TablePlanGroup>> groups() async => (await _pages(
    '/table-groups',
    'table_groups',
  )).map(TablePlanGroup.fromJson).toList();

  Future<TablePlanGroup> createGroup(String name, String commandId) async =>
      TablePlanGroup.fromJson(
        await request(
          '/table-groups',
          method: 'POST',
          body: {'name': name},
          commandId: commandId,
        ),
      );

  Future<void> reorderGroups(List<String> ids, String commandId) async {
    await request(
      '/table-groups/order',
      method: 'PUT',
      body: {'group_ids': ids},
      commandId: commandId,
    );
  }

  Future<List<Json>> tables() async => (await _pages('/tables', 'tables'))
      .where((row) => row['is_active'] != false && row['is_active'] != 0)
      .toList();

  Future<List<Json>> disabledTables() => _pages('/tables/disabled', 'tables');

  Future<Json> enableTable(String id, String commandId) => request(
    '/tables/${Uri.encodeComponent(id)}/enable',
    method: 'POST',
    body: const {},
    commandId: commandId,
  );

  Future<Json> createTable(
    String groupId,
    String number,
    TableAppearance appearance,
    String commandId,
  ) => request(
    '/tables',
    method: 'POST',
    body: {
      'group_id': groupId,
      'code': number,
      'shape': appearance.shape.wireName,
      'background_color': appearance.color,
    },
    commandId: commandId,
  );

  Future<Json> editTable(String id, Json body, String commandId) => request(
    '/tables/${Uri.encodeComponent(id)}',
    method: 'PUT',
    body: body,
    commandId: commandId,
  );

  Future<Json> tableRemoval(String id) =>
      request('/tables/${Uri.encodeComponent(id)}/removal');

  Future<Json> removeTable(
    String id,
    TableRemovalMode mode,
    bool preserveLocal,
    String commandId,
  ) => request(
    '/tables/${Uri.encodeComponent(id)}',
    method: 'DELETE',
    body: {'mode': mode.name, 'preserve_local': preserveLocal},
    commandId: commandId,
  );

  Future<TablePlanGroup> group(String id) async => TablePlanGroup.fromJson(
    await request('/table-groups/${Uri.encodeComponent(id)}/layout'),
  );
  Future<TablePlanGroup> save(TablePlanSave command) async =>
      TablePlanGroup.fromJson(
        await request(
          '/table-groups/${Uri.encodeComponent(command.groupId)}/layout',
          method: 'PUT',
          body: command.body,
          commandId: command.key,
        ),
      );
}
