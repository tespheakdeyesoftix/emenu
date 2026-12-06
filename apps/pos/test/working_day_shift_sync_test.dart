import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/sales/sale/sale_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late RegisterDatabase database;

  setUp(() async {
    database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await database.startStoreAuthority('store-epoch', 'Asia/Phnom_Penh');
  });

  Future<void> enqueue(List<String> kinds) async {
    for (final kind in kinds) {
      await database.appendStoreEvent(
        store: (await database.storeOperatingState())!,
        commandId: '$kind-command',
        resourceId: '$kind-id',
        operatorId: 'cashier',
        operatorName: 'Cashier',
        kind: kind,
        occurredAt: DateTime.utc(2026, 12, 5),
        settings: {},
        payload: {},
        activity: {},
        profileId: 'counter',
      );
    }
  }

  SaleSync worker(http.Response Function(http.Request, Json) respond) {
    final api = PosApi(
      'https://pos.example.test',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.path,
          ApiEndpoint.prefix + ApiEndpoint.storeOperations,
        );
        return respond(request, jsonObject(jsonDecode(request.body)));
      }),
    );
    addTearDown(api.close);
    final sync = SaleSync(database, api, (operator, profile, send) {
      expect(operator, 'cashier');
      expect(profile, 'counter');
      return send('token');
    });
    addTearDown(sync.close);
    return sync;
  }

  test(
    'retries the saved day and shift until acknowledged, then stops',
    () async {
      await enqueue(['open_day', 'open_shift', 'checkout']);
      await database.failStoreEvent(
        (await database.nextStoreEvent())!,
        const PosApiError(503, 'UNAVAILABLE', 'Later'),
        DateTime.now().add(const Duration(hours: 1)),
      );
      final calls = <(String?, Json)>[];
      final sync = worker((request, operation) {
        calls.add((request.headers['idempotency-key'], operation));
        if (calls.length == 1) {
          return http.Response('{}', 503, headers: {'retry-after': '0'});
        }
        return http.Response(jsonEncode({'id': operation['resource_id']}), 201);
      });

      expect(
        await sync.syncWorkingDayAndShift(),
        WorkingDayAndShiftSyncResult.synced,
      );
      expect(calls.map((call) => call.$1), [
        'open_day-command',
        'open_day-command',
        'open_shift-command',
      ]);
      expect(calls[0].$2, calls[1].$2);
      expect(await database.lastPendingWorkingDayOrShiftSequence(), isNull);
      final checkout = (await database.nextStoreEvent())!;
      expect(checkout.commandId, 'checkout-command');
      expect(checkout.attempts, 0);
    },
  );

  test('stops at an earlier sale when a later shift is pending', () async {
    await enqueue(['open_day', 'checkout', 'close_shift']);
    final kinds = <String>[];
    final sync = worker((request, operation) {
      kinds.add(operation['kind'] as String);
      return http.Response(jsonEncode({'id': operation['resource_id']}), 201);
    });

    await expectLater(
      sync.syncWorkingDayAndShift(),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'shift_sync_preceding_operation',
        ),
      ),
    );
    expect(kinds, ['open_day']);
    expect((await database.nextStoreEvent())?.kind, 'checkout');
    expect(await database.lastPendingWorkingDayOrShiftSequence(), 3);
  });

  test('a sales-only queue needs no working day or shift upload', () async {
    await enqueue(['checkout']);
    final sync = worker((request, operation) => fail('Unexpected upload'));

    expect(
      await sync.syncWorkingDayAndShift(),
      WorkingDayAndShiftSyncResult.upToDate,
    );
    expect((await database.nextStoreEvent())?.attempts, 0);
  });

  test('reports a server rejection and keeps the shift queued', () async {
    await enqueue(['open_shift', 'checkout']);
    final sync = worker(
      (request, operation) =>
          http.Response('{"code":"CASHIER_SHIFT_OPEN"}', 409),
    );

    await expectLater(
      sync.syncWorkingDayAndShift(),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'CASHIER_SHIFT_OPEN',
        ),
      ),
    );
    final shift = (await database.nextStoreEvent())!;
    expect(shift.commandId, 'open_shift-command');
    expect(shift.status, 'attention');
  });

  test(
    'closing the worker ends a scheduled wait and preserves the entry',
    () async {
      await enqueue(['open_shift']);
      final sync = worker(
        (request, operation) =>
            http.Response('{}', 503, headers: {'retry-after': '3600'}),
      );
      final attempted = database.watchStoreEventHead().firstWhere(
        (event) => event?.attempts == 1,
      );
      final upload = sync.syncWorkingDayAndShift();

      await attempted;
      await sync.close();
      expect(await upload, WorkingDayAndShiftSyncResult.cancelled);
      expect((await database.nextStoreEvent())?.status, 'pending');
    },
  );
}
