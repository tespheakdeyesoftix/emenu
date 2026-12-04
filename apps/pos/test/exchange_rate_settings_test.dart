import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/settings/widgets/exchange_rate_card.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'menu_reload_test.dart' show ReloadAccess, menuSnapshot, prepareDatabase;

class _Register extends RegisterController {
  _Register(super.database, this.client)
    : super(access: ReloadAccess(database, 'https://pos.example.test'));
  final PosApi client;
  @override
  PosApi get api => client;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'exchange editor checks the permission before opening and saving',
    (tester) async {
      final attempts = <(String, String)>[];
      final db = RegisterDatabase(NativeDatabase.memory());
      final client = PosApi(
        'https://pos.example.test',
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path.endsWith('/settings/exchange-rate'), isTrue);
          expect(request.headers['authorization'], 'Bearer token');
          final body = jsonObjectFromString(request.body);
          expect(body.keys, unorderedEquals(['base_currency', 'khr_per_usd']));
          expect(body['base_currency'], 'KHR');
          attempts.add((
            body['khr_per_usd'] as String,
            request.headers['idempotency-key']!,
          ));
          return http.Response('{}', attempts.length == 1 ? 503 : 201);
        }),
      );
      final register = _Register(db, client);
      await tester.runAsync(() async {
        await prepareDatabase(db);
        register.installation.value = await db.installation();
      });
      addTearDown(() async {
        client.close();
        await db.close();
      });
      final snapshot = menuSnapshot('old');
      final context = jsonObject(snapshot['context']);
      context['business'] = {
        'id': 'store',
        'currency': 'KHR',
        'secondary_currency': 'USD',
        'secondary_exchange_rate': '0.00025',
      };
      register.operator.value = const RegisterOperator(
        id: 'cashier',
        email: 'cashier@example.test',
        displayName: 'Cashier',
        role: 'editor',
        failedPins: 0,
        accessRevoked: false,
      );
      void setGrant(bool enabled) {
        register.snapshot.value = {
          ...snapshot,
          'context': {
            ...context,
            'operator': {
              'id': 'cashier',
              'role': 'editor',
              'permissions': {'allow_change_currency_exchange_rate': enabled},
            },
          },
        };
      }

      setGrant(false);
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(body: ExchangeRateCard(register: register)),
        ),
      );
      expect(tester.widget<ListTile>(find.byType(ListTile)).enabled, isFalse);
      await ExchangeRateDialog.open(
        tester.element(find.byType(ExchangeRateCard)),
        register,
      );
      expect(find.byType(ExchangeRateDialog), findsNothing);
      setGrant(true);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change exchange rate'));
      await tester.pumpAndSettle();
      expect(
        find.text('Base currency KHR · Second currency USD'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('1 USD = 4,000 KHR'),
        ),
        findsOneWidget,
      );
      for (final invalid in [
        '0.00',
        '0.999999999999999999999',
        '-4100',
        '1000000001',
      ]) {
        await tester.enterText(find.byType(TextFormField), invalid);
        await tester.tap(find.text('Save'));
        await tester.pump();
        expect(
          find.text('Enter a rate from 1 to 1,000,000,000.'),
          findsOneWidget,
        );
      }
      expect(attempts, isEmpty);
      await tester.enterText(
        find.byType(TextFormField),
        '4,100.1234567890123456789',
      );
      setGrant(false);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('PERMISSION_DENIED'.tr), findsOneWidget);
      expect(attempts, isEmpty);
      setGrant(true);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        find.text('Check your internet connection, then tap Save to retry.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(attempts.length, 2);
      expect(attempts.first.$1, '4100.1234567890123456789');
      expect(attempts.last, attempts.first);
      expect(find.byType(ExchangeRateDialog), findsNothing);
      Get.reset();
    },
  );

  test('rate notification updates the register and cached business profiles while preserving the cart', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    await prepareDatabase(db);
    final foreign = menuSnapshot('foreign');
    foreign['context']['business']['id'] = 'other-store';
    await db.saveSnapshot('other-store-profile', foreign);
    await db.saveSnapshot('second-profile', menuSnapshot('second'));
    const quote = '4100.000000000000123';
    final client = PosApi(
      'https://pos.example.test',
      client: MockClient((request) async {
        expect(request.url.path.endsWith('/settings/exchange-rate'), isTrue);
        expect(request.headers['authorization'], 'Bearer token');
        return http.Response(
          '{"business_id":"store","base_currency":"USD","secondary_exchange_rate":"$quote"}',
          200,
        );
      }),
    );
    final register = _Register(db, client);
    try {
      register.installation.value = await db.installation();
      register.operator.value = await db.operatorById('owner');
      register.snapshot.value = await db.readSnapshot('profile');
      await register.connectToApi('https://pos.example.test');
      register.stage.value = RegisterStage.ready;
      register.add(
        CartLine(
          jsonRows(register.snapshot.value!['catalog']['products']).single,
        ),
      );
      await register.sales.flushCart();
      final draft = (await db.cartDraft('owner', 'profile'))!.payload;
      expect(await register.refreshExchangeRate(), isTrue);
      expect(register.context['business']['secondary_exchange_rate'], quote);
      expect(register.message.value, 'exchange_rate_updated');
      expect(
        (await db.readSnapshot(
          'second-profile',
        ))!['context']['business']['secondary_exchange_rate'],
        quote,
      );
      expect(
        (await db.readSnapshot(
          'other-store-profile',
        ))!['context']['business']['secondary_exchange_rate'],
        '4000',
      );
      expect((await db.cartDraft('owner', 'profile'))!.payload, draft);
      register.message.value = null;
      expect(await register.refreshExchangeRate(), isTrue);
      expect(register.message.value, isNull);
    } finally {
      await register.stop();
      client.close();
      await db.close();
    }
  });
}
