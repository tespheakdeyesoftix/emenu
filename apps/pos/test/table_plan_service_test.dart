import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/table_plan/table_plan_models.dart';
import 'package:emenu_pos/features/table_plan/table_plan_service.dart';
import 'package:emenu_pos/features/table_plan/table_plan_image.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/table_plan_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'paired tills use authenticated cloud API, all pages and exact PUT retries',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      const setup = RegisterInstallation(
        id: 1,
        apiOrigin: 'https://pos.example.test',
        businessSlug: 'shop',
        businessId: 'business',
        branchId: 'branch',
        profileId: 'profile',
      );
      await db.into(db.registerInstallations).insert(setup);
      final register = RegisterController(db);
      register.installation.value = setup;
      register.operator.value = const RegisterOperator(
        id: 'staff',
        email: 'staff@example.test',
        role: 'staff',
        displayName: 'Cashier',
        failedPins: 0,
        accessRevoked: false,
      );
      register.paired.value = true;
      FlutterSecureStorage.setMockInitialValues({
        'emenu.pos.password.session.staff.profile': jsonEncode({
          'token': 'profile-bound-token',
          'expires_at': DateTime.now()
              .add(const Duration(hours: 1))
              .toIso8601String(),
        }),
      });
      final requests = <http.Request>[];
      final service = TablePlanService.forRegister(
        register,
        apiFactory: (origin) => PosApi(
          origin,
          client: MockClient((request) async {
            requests.add(request);
            expect(request.url.host, 'pos.example.test');
            expect(
              request.headers['Authorization'],
              'Bearer profile-bound-token',
            );
            if (request.url.path.contains('/layout/images')) {
              if (request.method == 'POST') {
                expect(
                  jsonDecode(request.body)['image'],
                  base64Encode([1, 2, 3]),
                );
                return http.Response(
                  jsonEncode({'id': 'a' * 64, 'width': 1, 'height': 1}),
                  201,
                );
              }
              return http.Response(
                jsonEncode({
                  'image': base64Encode([1, 2, 3]),
                }),
                200,
              );
            }
            if (request.method == 'PUT') {
              expect(
                request.headers['Content-Type'],
                contains('application/json'),
              );
              return http.Response(
                jsonEncode(
                  planGroup('main', layout: planLayout(), revision: 1),
                ),
                200,
              );
            }
            final page = request.url.queryParameters['page'];
            final groups = request.url.path.endsWith('/table-groups');
            expect(request.url.queryParameters['page_size'], '100');
            return http.Response(
              jsonEncode({
                groups ? 'table_groups' : 'tables': [
                  if (groups)
                    planGroup(page == '1' ? 'main' : 'empty')
                  else
                    planTable(page == '1' ? 't1' : 't2'),
                ],
                'has_more': page == '1',
              }),
              200,
            );
          }),
        ),
      );
      expect((await service.groups()).map((g) => g.id), ['main', 'empty']);
      expect((await service.tables()).map((t) => t['id']), ['t1', 't2']);
      final command = TablePlanSave(
        groupId: 'main',
        key: 'request-123',
        revision: 0,
        layout: planLayout(),
      );
      await service.save(command);
      await service.save(command);
      final puts = requests.where((r) => r.method == 'PUT').toList();
      expect(puts[0].bodyBytes, puts[1].bodyBytes);
      expect(
        puts[0].headers['Idempotency-Key'],
        puts[1].headers['Idempotency-Key'],
      );
      expect(puts[0].body, command.bodyText);
      expect(requests, hasLength(6));
      final image = await service.uploadImage(
        'main',
        PreparedFloorPlanImage(Uint8List.fromList([1, 2, 3]), 1, 1),
      );
      expect(await service.image('main', image), [1, 2, 3]);
      expect(
        requests.last.url.path,
        endsWith('/table-groups/main/layout/images/${image.id}'),
      );
    },
  );
}
