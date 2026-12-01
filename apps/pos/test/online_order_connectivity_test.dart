import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/online_orders/online_order_api.dart';
import 'package:emenu_pos/features/online_orders/online_order_mapping.dart';
import 'package:emenu_pos/features/online_orders/online_order_service.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'online_order_test.dart' as online;
import 'register_authority_test.dart' as fixture;

class HttpOnlyOrders extends OnlineOrderApi {
  HttpOnlyOrders(super.api)
    : super(
        withSession: <T>(Future<T> Function(String) action) =>
            action('session'),
      );
  @override
  Future<WebSocket> connect() async =>
      throw const WebSocketException('Use HTTP');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  test('cached orders and a local store connection cannot bypass internet verification', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    await fixture.prepare(db);
    final snapshot = fixture.snapshot('morning');
    snapshot['catalog']['products'] = [online.product];
    await db.saveSnapshot(fixture.profileId, snapshot);
    final register = RegisterController(db)
      ..installation.value = await db.installation()
      ..operator.value = await db.operatorById('owner')
      ..snapshot.value = snapshot;
    var reachable = true;
    var patches = 0;
    final transport = PosApi(
      'https://orders.test',
      client: MockClient((request) async {
        if (!reachable) throw http.ClientException('Network disconnected');
        if (request.method == 'PATCH') {
          patches++;
          return http.Response('{}', 200);
        }
        return http.Response(
          jsonEncode(
            request.url.path.endsWith('/online_1')
                ? {
                    'order': online.order().data,
                    'products': online.order().products,
                  }
                : {
                    'orders': [online.order().data],
                    'has_more': false,
                  },
          ),
          200,
        );
      }),
    );
    final api = HttpOnlyOrders(transport);
    final service = Get.put(
      OnlineOrderService(register, apiFactory: (_) => api),
    );
    addTearDown(() async {
      Get.delete<OnlineOrderService>(force: true);
      await register.sales.flushCart();
      transport.close();
      await db.close();
      Get.reset();
    });
    for (var i = 0; i < 100 && service.orders.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(service.orders, hasLength(1));
    // This is the local store's connection flag, not proof of internet access.
    register.online.value = true;
    register.paired.value = true;
    reachable = false;
    final internetRequired = isA<PosApiError>().having(
      (e) => e.code,
      'code',
      OnlineOrderApi.internetRequiredCode,
    );
    await service.refresh();
    expect(service.connectionUnavailable.value, isTrue);
    expect(service.orders, hasLength(1)); // Last list remains visibly offline.
    await expectLater(service.detail('online_1'), throwsA(internetRequired));
    await expectLater(
      service.cancel(online.order()),
      throwsA(internetRequired),
    );
    await expectLater(
      api.update('online_1', {'status': 'cancelled'}),
      throwsA(internetRequired),
    );
    expect(patches, 0);

    register.sales.selectTable('table');
    register.add(
      mapOnlineOrderLine(online.order(), online.item('line_1'), [
        online.product,
      ]),
    );
    expect(await register.sales.submitOrder(), isFalse);
    expect(register.message.value, OnlineOrderApi.internetRequiredCode);
    expect(register.sales.cart, hasLength(1));
    expect(
      await db.watchHeldBills(profileId: fixture.profileId).first,
      isEmpty,
    );
    expect(await service.store.records('store'), isEmpty);

    reachable = true;
    await service.refresh();
    expect(service.connectionUnavailable.value, isFalse);
    expect(service.error.value, isNull);
    expect((await service.detail('online_1')).id, 'online_1');
  });
}
