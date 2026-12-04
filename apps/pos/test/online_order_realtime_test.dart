import 'package:emenu_pos/features/online_orders/online_order_api.dart';

import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/online_orders/online_order_service.dart';

import 'online_order_test.dart' as online;
import 'register_authority_test.dart' as fixture;

class _EventRegister extends RegisterController {
  _EventRegister(super.database);
  int rateRefreshes = 0;

  @override
  Future<bool> refreshExchangeRate() async {
    rateRefreshes++;
    return true;
  }
}

Future<void> until(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Online-order event did not arrive');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  test('real socket notifications are scoped, deduplicated and expire; failed reviews retry from durable queue', () async {
    var soundCount = 0;
    const soundChannel = MethodChannel('emenu/notification_sound');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(soundChannel, (call) async {
      expect(call.method, 'play');
      soundCount++;
      if (soundCount == 2) throw PlatformException(code: 'audio_unavailable');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(soundChannel, null));
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <WebSocket>[];
    final orders = <Json>[online.order().data];
    final patches = <Json>[];
    var failPatch = true;
    final listening = server.listen((request) async {
      expect(
        request.headers.value('Authorization'),
        'Bearer possession_test-token',
      );
      if (request.uri.path.endsWith('/ws')) {
        final socket = await WebSocketTransformer.upgrade(request);
        sockets.add(socket);
        return;
      }
      request.response.headers.contentType = ContentType.json;
      if (request.method == 'PATCH') {
        patches.add(
          jsonObject(jsonDecode(await utf8.decoder.bind(request).join())),
        );
        request.response.statusCode = failPatch ? 503 : 200;
        request.response.write(
          jsonEncode(
            failPatch ? {'error': 'Try again'} : {'status': 'accepted'},
          ),
        );
      } else if (request.uri.pathSegments.last != 'online-orders') {
        final row = orders.firstWhere(
          (row) => row['id'] == request.uri.pathSegments.last,
        );
        request.response.write(
          jsonEncode({'order': row, 'products': online.order().products}),
        );
      } else {
        request.response.write(
          jsonEncode({'orders': orders, 'has_more': false}),
        );
      }
      await request.response.close();
    });
    final db = RegisterDatabase(NativeDatabase.memory());
    await fixture.prepare(db);
    final setup = (await db.installation())!;
    final register = _EventRegister(db)
      ..snapshot.value = fixture.snapshot('morning')
      ..operator.value = await db.operatorById('owner')
      ..installation.value = setup.copyWith(
        apiOrigin: 'http://127.0.0.1:${server.port}',
      );
    final transport = PosApi('http://127.0.0.1:${server.port}');
    register.snapshot.value!['context']['profile']['config'] = {
      ...fixture.config,
      'accept_online_order': true,
    };
    addTearDown(transport.close);
    final service = Get.put(
      OnlineOrderService(
        register,
        apiFactory: (_) => OnlineOrderApi(
          transport,
          withSession: <T>(Future<T> Function(String) action) =>
              action('possession_test-token'),
        ),
      ),
    );
    addTearDown(() async {
      Get.delete<OnlineOrderService>(force: true);
      for (final socket in sockets) {
        await socket.close();
      }
      await listening.cancel();
      await server.close(force: true);
      await db.close();
      Get.reset();
    });
    await until(() => service.unaccepted == 1 && service.live.value);
    expect(service.unaccepted, 1);
    expect(service.live.value, isTrue);
    expect(service.notification.value, isNull); // Startup is not a new order.
    expect(soundCount, 0);
    sockets.last.add(jsonEncode({'type': 'exchange_rate.changed'}));
    await until(() => register.rateRefreshes == 1);
    expect(service.notification.value, isNull);
    expect(soundCount, 0);
    sockets.last.add(
      jsonEncode({
        'type': 'order.submitted',
        'order': {
          ...online.order().data,
          'id': 'wrong_branch',
          'branch_id': 'other',
        },
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(service.notification.value, isNull);
    final older = {
      ...online.order().data,
      'id': 'older',
      'posting_date': '2026-11-10',
    };
    orders.add(older);
    sockets.last.add(jsonEncode({'type': 'order.submitted', 'order': older}));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(service.notification.value, isNull);
    final fresh = {
      ...online.order().data,
      'id': 'fresh',
      'order_number': '261111-003',
      'posting_date': '2026-11-12',
    };
    orders.add(fresh);
    sockets.last.add(jsonEncode({'type': 'order.submitted', 'order': fresh}));
    await until(
      () =>
          service.notification.value?.id == 'fresh' && service.unaccepted == 3,
    );
    expect((await service.detail('fresh')).date, '2026-11-12');
    expect(soundCount, 1); // Wrong branch and earlier dates stayed silent.
    expect((await service.detail('older')).submitted, isTrue);
    older['status'] = 'accepted';
    await service.refresh();
    expect(service.unaccepted, 2);
    await expectLater(service.detail('older'), throwsFormatException);
    service.notification.value = null;
    sockets.last.add(jsonEncode({'type': 'order.submitted', 'order': fresh}));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(service.notification.value, isNull); // Same event never reappears.
    expect(soundCount, 1);
    final next = {...fresh, 'id': 'expires'};
    orders.add(next);
    sockets.last.add(jsonEncode({'type': 'order.submitted', 'order': next}));
    await until(() => service.notification.value?.id == 'expires');
    await until(() => soundCount == 2); // Audio errors do not block the alert.
    await Future<void>.delayed(const Duration(milliseconds: 5150));
    expect(service.notification.value?.id, 'expires');
    await Future<void>.delayed(const Duration(milliseconds: 5000));
    expect(service.notification.value, isNull);
    orders.add({...fresh, 'id': 'poll_only'});
    await service.refresh();
    await until(() => soundCount == 3);
    expect(service.notification.value?.id, 'poll_only');
    await service.refresh();
    expect(soundCount, 3);
    orders.last['status'] = 'accepted';
    await service.refresh();
    expect(service.notification.value, isNull);
    register.snapshot.value!['context']['profile']['config'] = {
      ...fixture.config,
      'accept_online_order': false,
    };
    orders.add({...fresh, 'id': 'disabled'});
    await service.refresh();
    expect(soundCount, 3); // Disabled profiles never play notification audio.
    await service.store.recordBill(
      business: 'store',
      billId: 'saved_bill',
      submit: true,
      lines: [
        {
          'online_order': {
            'id': 'online_1',
            'product_ids': ['line_1', 'line_2'],
          },
          'online_order_product_id': 'line_1',
        },
      ],
    );
    await service.syncReviews();
    expect((await service.store.records('store')).single['state'], 'pending');
    expect(service.syncError.value, isNotNull);
    failPatch = false;
    await service.syncReviews();
    expect(
      (await service.store.records('store')).single['state'],
      'acknowledged',
    );
    expect(service.syncError.value, isNull);
    expect(patches.length, 2);
    expect(patches.first, patches.last);
    expect(patches.last['products'], [
      {'id': 'line_1', 'status': 'accepted'},
      {'id': 'line_2', 'status': 'rejected'},
    ]);
  });
}
