import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/online_order_store.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/online_orders/online_order_api.dart';
import 'package:emenu_pos/features/online_orders/online_order_model.dart';
import 'package:emenu_pos/features/online_orders/online_order_mapping.dart';

import 'register_authority_test.dart' as fixture;

final product = <String, dynamic>{
  ...fixture.coffee,
  'code': 'COF',
  'allow_send_to_kitchen': true,
  'printers': [
    {'id': 'bar'},
  ],
  'portions': [
    {'id': 'large', 'name': 'Large', 'price_minor': 250},
  ],
  'modifier_groups': [
    {
      'id': 'milk',
      'label_en': 'Milk',
      'required': true,
      'multiple': false,
      'options': [
        {'id': 'oat', 'label_en': 'Oat milk', 'price_minor': 50},
      ],
    },
  ],
};
Json item(String id) => {
  'id': id,
  'product_id': 'coffee',
  'product_code': 'COF',
  'name': 'Coffee',
  'quantity': 2,
  'price': 3,
  'total_amount': 6,
  'portion_id': 'large',
  'portion_name': 'Large',
  'modifiers': [
    {'id': 'oat', 'group_id': 'milk', 'prefix': ''},
  ],
  'note': 'Less ice',
};
OnlineOrder order() => OnlineOrder(
  {
    'id': 'online_1',
    'order_number': '261111-001',
    'table_id': 'table',
    'table_code': 'A1',
    'total_quantity': 4,
    'status': 'submitted',
    'branch_id': 'branch',
    'posting_date': '2026-11-11',
    'total_amount': 12,
    'currency': 'USD',
  },
  [item('line_1'), item('line_2')],
);

void main() {
  tz.initializeTimeZones();
  test('mapping preserves portion, options, note, source line IDs and kitchen routing', () {
    final source = order();
    final mapped = mapOnlineOrderLine(source, source.products.first, [product]);
    expect(mapped.portion?['id'], 'large');
    expect(mapped.unit, 300);
    expect(mapped.modifiers.single['group_id'], 'milk');
    expect(mapped.ticketModifiers.single['section'], {'label_en': 'Milk'});
    expect(mapped.product['printers'], [
      {'id': 'bar'},
    ]);
    expect(mapped.note, 'Less ice');
    expect(mapped.canMerge, isFalse);
    final restored = CartLine.fromHeldSnapshot(mapped.heldSnapshot);
    expect(restored.order, {'status': 'new', ...mapped.order});
    expect(restored.request['online_order_product_id'], 'line_1');
    expect(restored.order['online_order']['product_ids'], ['line_1', 'line_2']);
  });
  test('blank portions resolve Normal and retain options, prices and kitchen routing', () {
    final normalProduct = {
      ...product,
      'portions': [
        {'id': 'normal', 'label_en': 'Normal', 'price_minor': 200},
        ...jsonRows(product['portions']),
      ],
    };
    for (final name in [null, '', '  ', 'Normal']) {
      for (final id in [null, '', '  ']) {
        final mapped = mapOnlineOrderLine(
          order(),
          {...item('line_1'), 'portion_id': id, 'portion_name': name},
          [normalProduct],
        );
        expect(mapped.portion?['id'], 'normal');
        expect(mapped.request['portion_id'], 'normal');
        expect(mapped.unit, 250);
        expect(mapped.modifiers.single['id'], 'oat');
        expect(mapped.product['printers'], product['printers']);
        expect(mapped.note, 'Less ice');
        expect(mapped.order['online_order_product_id'], 'line_1');
      }
    }
    // An explicit ID always wins, even if the online display name is blank.
    expect(
      mapOnlineOrderLine(
        order(),
        {...item('line_1'), 'portion_name': ''},
        [normalProduct],
      ).portion?['id'],
      'large',
    );
  });
  test('Normal uses base product when no portions exist without hiding unavailable selections', () {
    final base = {...product, 'portions': <Json>[]};
    for (final name in [null, '', '  ', 'Normal']) {
      final mapped = mapOnlineOrderLine(
        order(),
        {...item('line_1'), 'portion_id': null, 'portion_name': name},
        [base],
      );
      expect(mapped.portion, isNull);
      expect(mapped.unit, 150);
    }
    for (final portions in [
      jsonRows(product['portions']),
      [
        {'id': 'normal_1', 'label': 'Normal', 'price_minor': 100},
        {'id': 'normal_2', 'label_en': 'Normal', 'price_minor': 200},
      ],
    ]) {
      expect(
        () => mapOnlineOrderLine(
          order(),
          {...item('line_1'), 'portion_id': null, 'portion_name': ''},
          [
            {...product, 'portions': portions},
          ],
        ),
        throwsFormatException,
      );
    }
    expect(
      () => mapOnlineOrderLine(
        order(),
        {...item('line_1'), 'portion_id': 'missing', 'portion_name': ''},
        [base],
      ),
      throwsA(isA<PosApiError>()),
    );
    expect(
      () => mapOnlineOrderLine(
        order(),
        {...item('line_1'), 'portion_id': null, 'portion_name': 'Large'},
        [base],
      ),
      throwsFormatException,
    );
  });
  test('unavailable IDs and ambiguous legacy portions cannot silently become plain products', () {
    final source = order();
    expect(
      () => mapOnlineOrderLine(
        source,
        {...item('line_1'), 'product_id': 'missing'},
        [product],
      ),
      throwsFormatException,
    );
    expect(
      () => mapOnlineOrderLine(
        source,
        {...item('line_1'), 'modifiers': []},
        [product],
      ),
      throwsA(isA<PosApiError>()),
    );
    expect(
      () => mapOnlineOrderLine(
        source,
        {
          ...item('line_1'),
          'modifiers': [
            {'id': 'bad'},
          ],
        },
        [product],
      ),
      throwsFormatException,
    );
    final legacy = {...item('line_1'), 'portion_id': null};
    expect(
      mapOnlineOrderLine(source, legacy, [product]).portion?['id'],
      'large',
    );
    expect(
      () => mapOnlineOrderLine(source, legacy, [
        {
          ...product,
          'portions': [
            {'id': 'one', 'name': 'Large', 'price_minor': 100},
            {'id': 'two', 'name': 'Large', 'price_minor': 200},
          ],
        },
      ]),
      throwsFormatException,
    );
  });
  test('uses the online price list while retaining current catalog prices', () {
    final source = order();
    final priced = {
      ...product,
      'portions': [
        {
          'id': 'large',
          'name': 'Large',
          'price_minor': 250,
          'prices_by_list': {'evening': 400},
        },
      ],
    };
    final mapped = mapOnlineOrderLine(
      source,
      {...item('line_1'), 'price_list_id': 'evening'},
      [priced],
      priceCatalog: {
        'price_lists': [
          {'id': 'evening'},
        ],
        'normal_price_list_id': 'normal',
      },
    );
    expect(mapped.unit, 450);
    expect(mapped.priceListId, 'evening');
  });
  test('unchanged current orders and backlog revalidate independently', () async {
    var requests = 0, validations = 0;
    final transport = PosApi('https://example.test', client: MockClient((request) async {
      requests++;
      final params = request.url.queryParameters;
      final previous = params.containsKey('posting_date_before');
      final etag = previous ? '"before"' : '"current"';
      final headers = {'etag': etag, 'x-orders-revision': etag};
      if (request.headers['if-none-match'] == etag) {
        validations++;
        return http.Response('', 304, headers: headers);
      }
      final page = params['page']!;
      return http.Response(jsonEncode({
        'orders': [{...order().data, 'id': 'order_$page',
          'posting_date': previous ? '2026-11-10' : '2026-11-11'}],
        'has_more': page == '1',
      }), 200, headers: headers);
    }));
    addTearDown(transport.close);
    final api = OnlineOrderApi(transport, withSession: <T>(Future<T> Function(String) action) => action('secret'));
    for (final earlier in [false, true, false, true]) {
      final rows = await api.list(date: '2026-11-11', branchId: 'branch', earlierPending: earlier);
      expect(rows.map((row) => row.id), ['order_1', 'order_2']);
    }
    expect(requests, 6);
    expect(validations, 2);
  });

  test('API paginates branch orders on or after the working date and sends exact review shape', () async {
    final requests = <http.Request>[];
    final transport = PosApi(
      'https://example.test',
      client: MockClient((request) async {
        requests.add(request);
        expect(request.headers['authorization'], 'Bearer secret');
        expect(
          request.url.path,
          startsWith('/api/integrations/pos/v1/online-orders'),
        );
        if (request.method == 'PATCH') return http.Response('{}', 200);
        if (request.url.path.endsWith('/online_1')) {
          return http.Response(
            jsonEncode({'order': order().data, 'products': order().products}),
            200,
          );
        }
        final page = request.url.queryParameters['page'];
        expect(request.url.queryParameters['include_total'], '0');
        expect(request.url.queryParameters['posting_date_before'],
            request.url.queryParameters['status'] == 'submitted' ? '2026-11-11' : isNull);
        expect(request.url.queryParameters['posting_date_from'],
            request.url.queryParameters['status'] == 'submitted' ? isNull : '2026-11-11');
        expect(
          request.url.queryParameters.containsKey('posting_date'),
          isFalse,
        );
        expect(request.url.queryParameters['branch_id'], 'branch');
        return http.Response(
          jsonEncode({
            'orders': [
              {
                ...order().data,
                'id': 'page_$page',
                'posting_date': page == '1' ? '2026-11-11' : '2026-11-12',
              },
              {
                ...order().data,
                'id': 'other_date',
                'posting_date': '2026-11-10',
              },
              {...order().data, 'id': 'other_branch', 'branch_id': 'elsewhere'},
            ],
            'has_more': page == '1',
          }),
          200,
        );
      }),
    );
    addTearDown(transport.close);
    final api = OnlineOrderApi(
      transport,
      withSession: <T>(Future<T> Function(String) action) => action('secret'),
    );
    expect(
      (await api.list(date: '2026-11-11', branchId: 'branch')).map((o) => o.id),
      ['page_1', 'page_2'],
    );
    expect((await api.detail('online_1')).products.length, 2);
    final backlog = await api.list(date: '2026-11-11', branchId: 'branch', earlierPending: true);
    expect(backlog.map((o) => o.id), ['other_date']);
    expect(requests.last.url.queryParameters['status'], 'submitted');
    final review = {
      'status': 'accepted',
      'products': [
        {'id': 'line_1', 'status': 'accepted'},
        {'id': 'line_2', 'status': 'rejected'},
      ],
    };
    await api.update('online_1', review);
    expect(jsonDecode(requests.last.body), review);
  });

  test('hold stages review; submit atomically queues decisions and preserves kitchen options; replay is idempotent', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    final snapshot = fixture.snapshot('morning');
    snapshot['catalog'] = {
      'products': [product],
    };
    snapshot['context']['capabilities']['split_bill'] = true;
    snapshot['context']['capabilities']['additional_table_bills'] = true;
    snapshot['context']['printers'] = [
      {'id': 'bar', 'printer_name': 'Bar', 'printer_type': 'KOT Printer'},
    ];
    await db.saveSnapshot(fixture.profileId, snapshot);
    final authority = RegisterAuthority(db, now: () => fixture.overnight);
    final mapped = mapOnlineOrderLine(order(), item('line_1'), [product]);
    final body = {
      ...fixture.order(),
      'cart_line_edits_version': 1,
      'quote': [mapped.quote(fixture.config)],
      'total_minor': mapped.totals(fixture.config).total,
    };
    final store = OnlineOrderStore(db);
    await authority.execute(
      commandId: 'online_bill',
      operatorId: 'owner',
      action: RegisterAction.hold,
      body: body,
    );
    expect((await store.records('store')).single['state'], 'staged');
    final held = (await db.heldBill(fixture.profileId, 'online_bill'))!;
    final restored = CartLine.billLines(jsonObjectFromString(held.payload))
        .single;
    expect(restored.order['online_order_product_id'], 'line_1');
    expect(restored.product['printers'], [
      {'id': 'bar'},
    ]);
    final submit = {
      ...body,
      'bill_id': held.id,
      'bill_revision': held.revision,
      'quote': [restored.quote(fixture.config)],
      'submit_order': true,
      'table_status': 'occupied',
    };
    for (var i = 0; i < 2; i++) {
      await authority.execute(
        commandId: 'submit_online',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: submit,
      );
    }
    final saved = (await store.records('store')).single;
    expect(saved['state'], 'pending');
    expect(saved['review'], {
      'status': 'accepted',
      'products': [
        {'id': 'line_1', 'status': 'accepted'},
        {'id': 'line_2', 'status': 'rejected'},
      ],
    });
    final submitted = CartLine.billLines(
      jsonObjectFromString(
        (await db.heldBill(fixture.profileId, 'online_bill'))!.payload,
      ),
    ).single;
    expect(submitted.submitted, isTrue);
    expect(submitted.portion?['id'], 'large');
    expect(submitted.modifiers.single['id'], 'oat');
    expect((await db.select(db.submittedOrderJobs).get()).length, 1);
    final jobs = await db.select(db.kitchenPrintJobs).get();
    expect(jobs.length, 1);
    expect(jobs.single.printerId, 'bar');
    expect(jobs.single.payload, contains('Oat milk'));
    await store.acknowledge('store', order().id);
    expect((await store.records('store')).single['state'], 'acknowledged');
    await authority.execute(
      commandId: 'split_online',
      operatorId: 'owner',
      action: RegisterAction.hold,
      body: {
        'bill_id': 'online_bill',
        'bill_revision': 2,
        'expected_context': body['expected_context'],
        'split_parts': [
          [1000],
          [1000],
        ],
      },
    );
    final sibling =
        (await db.watchHeldBills(profileId: fixture.profileId).first)
            .firstWhere((b) => b.id != 'online_bill');
    final splitLine = CartLine.billLines(jsonObjectFromString(sibling.payload))
        .single;
    await authority.execute(
      commandId: 'save_split_online',
      operatorId: 'owner',
      action: RegisterAction.hold,
      body: {
        ...body,
        'bill_id': sibling.id,
        'bill_revision': sibling.revision,
        'quote': [splitLine.quote(fixture.config)],
        'total_minor': splitLine.totals(fixture.config).total,
        'table_status': 'occupied',
        'submit_order': true,
      },
    );
    expect((await store.records('store')).single['state'], 'acknowledged');
    expect((await db.select(db.kitchenPrintJobs).get()).length, 1);
  });

  test('reaccept preserves prior decisions, restores cancelled drafts and prints only new items', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    final data = fixture.snapshot('morning');
    data['catalog'] = {
      'products': [product],
    };
    data['context']['printers'] = [
      {'id': 'bar', 'printer_name': 'Bar', 'printer_type': 'KOT Printer'},
    ];
    await db.saveSnapshot(fixture.profileId, data);
    final authority = RegisterAuthority(db, now: () => fixture.overnight);
    final store = OnlineOrderStore(db);
    final first = mapOnlineOrderLine(order(), item('line_1'), [product]);
    Future<Json> save(
      String command,
      List<CartLine> lines, {
      int? revision,
      bool submit = true,
    }) => authority.execute(
      commandId: command,
      operatorId: 'owner',
      action: RegisterAction.hold,
      body: {
        ...fixture.order(),
        'cart_line_edits_version': 1,
        if (revision != null) ...{
          'bill_id': 'original',
          'bill_revision': revision,
        },
        'quote': lines.map((line) => line.quote(fixture.config)).toList(),
        'total_minor': lines.fold<int>(
          0,
          (sum, line) => sum + line.totals(fixture.config).total,
        ),
        'submit_order': submit,
        'table_status': 'occupied',
      },
    );
    await save('original', [first]);
    await store.acknowledge('store', order().id);
    final prior = (await store.records('store')).single;
    final reviewed = OnlineOrder(
      {...order().data, 'status': 'accepted'},
      [
        {...item('line_1'), 'status': 'accepted'},
        {...item('line_2'), 'status': 'rejected'},
      ],
    );
    final rejected = mapOnlineOrderLine(reviewed, reviewed.products.last, [
      product,
    ]);
    final old = CartLine.billLines(
      jsonObjectFromString(
        (await db.heldBill(fixture.profileId, 'original'))!.payload,
      ),
    ).single;
    expect(old.submitted, isTrue);
    await save('stage_reaccept', [old, rejected], revision: 1, submit: false);
    expect((await store.records('store')).single['state'], 'staged');
    expect((await db.select(db.kitchenPrintJobs).get()).length, 1);
    await save('remove_reaccept', [old], revision: 2, submit: false);
    expect((await store.records('store')).single, prior);
    await save('submit_reaccept', [old, rejected], revision: 3);
    final pending = (await store.records('store')).single;
    expect(pending['state'], 'pending');
    expect(pending['review']['reaccept'], isTrue);
    expect(pending['review']['products'], [
      {'id': 'line_1', 'status': 'accepted'},
      {'id': 'line_2', 'status': 'accepted'},
    ]);
    final kitchen = await db.select(db.kitchenPrintJobs).get();
    expect(kitchen.length, 2);
    expect(kitchen.last.payload, contains('Oat milk'));
    await store.acknowledge('store', reviewed.id);
    final acknowledged = (await store.records('store')).single;
    expect(acknowledged['review'].containsKey('_previous'), isFalse);
    await expectLater(
      store.recordBill(
        business: 'store',
        billId: 'other',
        lines: [rejected.quote(fixture.config)],
        submit: true,
      ),
      throwsFormatException,
    );
    expect((await store.records('store')).single, acknowledged);
  });

  test('duplicate import rolls back new bill; failed submit never queues acceptance', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await fixture.prepare(db);
    final snapshot = fixture.snapshot('morning');
    snapshot['context']['capabilities']['additional_table_bills'] = true;
    await db.saveSnapshot(fixture.profileId, snapshot);
    final authority = RegisterAuthority(db, now: () => fixture.overnight);
    final body = fixture.order();
    body['quote'][0]['online_order'] = {
      'id': 'online_1',
      'product_ids': ['one', 'two'],
      'table_id': 'table',
    };
    body['quote'][0]['online_order_product_id'] = 'one';
    await authority.execute(
      commandId: 'first_bill',
      operatorId: 'owner',
      action: RegisterAction.hold,
      body: body,
    );
    await expectLater(
      authority.execute(
        commandId: 'second_bill',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: {...body, 'additional_table_bill': true},
      ),
      throwsA(fixture.errorCode('ONLINE_ORDER_ALREADY_IMPORTED')),
    );
    expect(await db.heldBill(fixture.profileId, 'second_bill'), isNull);
    await expectLater(
      authority.execute(
        commandId: 'failed_submit',
        operatorId: 'owner',
        action: RegisterAction.hold,
        body: {
          ...body,
          'bill_id': 'first_bill',
          'bill_revision': 99,
          'submit_order': true,
          'table_status': 'occupied',
        },
      ),
      throwsA(fixture.errorCode('BILL_CHANGED')),
    );
    expect(
      (await OnlineOrderStore(db).records('store')).single['state'],
      'staged',
    );
  });
  test(
    'schema 35 upgrades the review queue without losing the register',
    () async {
      final temp = await Directory.systemTemp.createTemp(
        'online-order-migration-',
      );
      addTearDown(() => temp.delete(recursive: true));
      final file = File('${temp.path}/register.sqlite');
      final old = RegisterDatabase(NativeDatabase(file));
      await fixture.prepare(old);
      await old.customStatement('DROP TABLE online_order_reviews');
      await old.customStatement(
        'ALTER TABLE register_ui_preferences DROP COLUMN product_sort',
      );
      await old.customStatement(
        'ALTER TABLE register_ui_preferences DROP COLUMN catalog_sorting',
      );
      await old.customStatement(
        'ALTER TABLE register_ui_preferences DROP COLUMN show_product_images',
      );
      await old.customStatement(
        'ALTER TABLE register_ui_preferences DROP COLUMN cart_position',
      );
      await old.customStatement('PRAGMA user_version = 35');
      await old.close();
      final migrated = RegisterDatabase(NativeDatabase(file));
      addTearDown(migrated.close);
      expect((await migrated.installation())?.businessId, 'store');
      expect(await OnlineOrderStore(migrated).records('store'), isEmpty);
      await OnlineOrderStore(migrated).recordBill(
        business: 'store',
        billId: 'bill',
        submit: true,
        lines: [
          {
            'online_order': {
              'id': 'source',
              'product_ids': ['item'],
            },
            'online_order_product_id': 'item',
          },
        ],
      );
      expect(
        (await OnlineOrderStore(
          migrated,
        ).records('store', state: 'pending')).length,
        1,
      );
    },
  );
}
