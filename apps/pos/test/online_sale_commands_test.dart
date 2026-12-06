import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_access.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'register_authority_test.dart' as fixture;

class _Access extends RegisterAccess {
  _Access(super.database);

  @override
  Future<T> withSession<T>(
    PosApi api,
    String operatorId,
    Future<T> Function(String) request, {
    String? profileId,
  }) => request('token');
}

class _Register extends RegisterController {
  _Register(super.database, this.api) : super(access: _Access(database));

  @override
  final PosApi api;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  test('direct till retries an uncertain checkout without a local sale or a second payment', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    await fixture.prepare(db);
    final snapshot = fixture.snapshot('morning');
    snapshot['context']['capabilities']['direct_sale_checkout'] = true;
    final requests = <http.Request>[];
    final api = PosApi(
      'https://pos.example.test',
      client: MockClient((request) async {
        requests.add(request);
        if (requests.length == 1) throw http.ClientException('Response lost');
        final id =
            request.url.pathSegments[request.url.pathSegments.length - 2];
        return http.Response(
          jsonEncode({
            'id': id,
            'status': 'paid',
            'branch_id': 'branch',
            'document_number': 'SALE-00001',
            'updated_at': '2026-11-11T18:30:00Z',
          }),
          201,
        );
      }),
    );
    addTearDown(() async {
      api.close();
      await db.close();
    });
    final register = _Register(db, api)
      ..installation.value = await db.installation()
      ..operator.value = await db.operatorById('owner')
      ..snapshot.value = snapshot;
    final order = fixture.order();
    final payment = {
      ...order,
      'payments': [
        {
          'payment_type_id': 'cash',
          'currency': 'USD',
          'amount_minor': order['total_minor'],
        },
      ],
    };

    await expectLater(
      register.sendCommand(RegisterAction.checkout, payment),
      throwsA(isA<FormatException>()),
    );
    expect(requests, isEmpty);
    register.online.value = true;
    await expectLater(
      register.sendCommand(RegisterAction.checkout, payment),
      throwsA(isA<PosApiError>()),
    );
    expect(register.commandPending.value, isTrue);
    expect(await db.hasUnsentSales(), isFalse);

    final result = await register.sendCommand(RegisterAction.checkout, payment);
    expect(requests, hasLength(2));
    expect(requests.last.url, requests.first.url);
    expect(
      requests.last.headers['idempotency-key'],
      requests.first.headers['idempotency-key'],
    );
    final payload = jsonObjectFromString(requests.last.body);
    expect(payload['settlement']['payments'], payment['payments']);
    expect(payload.containsKey('document_claim'), isFalse);
    expect(result['hosted_sale']['document_number'], 'SALE-00001');
    expect(result['hosted_sale']['branch_id'], 'branch');
    expect(await db.tillCommand('owner'), isNull);
    expect(await db.hasUnsentSales(), isFalse);
  });
}
