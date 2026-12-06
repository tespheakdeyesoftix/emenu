import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/sales/sale/cart_line.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'register_authority_test.dart' as fixture;

void main() {
  timezones.initializeTimeZones();
  late RegisterDatabase database;
  late RegisterAuthority authority;

  Future<Json> send(
    String id,
    Json input, {
    RegisterAction action = RegisterAction.hold,
  }) => authority.execute(
    commandId: id,
    operatorId: 'owner',
    action: action,
    body: input,
  );

  setUp(() async {
    database = RegisterDatabase(NativeDatabase.memory());
    await fixture.prepare(database);
    final snapshot = fixture.snapshot('morning');
    (snapshot['context']['capabilities'] as Map<String, bool>).addAll({
      'split_bill': true,
      'table_bill_split': true,
      'additional_table_bills': true,
      'bill_request_lock': true,
    });
    await database.saveSnapshot(fixture.profileId, snapshot);
    authority = RegisterAuthority(database, now: () => fixture.overnight);
    await send('original', {
      ...fixture.order(quantity: 2),
      'submit_order': true,
      'table_status': 'occupied',
    });
  });

  tearDown(() => database.close());

  Json splitRequest() => {
    'bill_id': 'original',
    'bill_revision': 1,
    'expected_context': fixture.order()['expected_context'],
    'split_parts': [
      [1000],
      [1000],
    ],
    'request_bill': true,
  };

  test('table requests skip held and already requested bills and preserve unrelated drafts', () async {
    await send('held_draft', {
      ...fixture.order(),
      'additional_table_bill': true,
    });
    await send('already_requested', {
      ...fixture.order(),
      'additional_table_bill': true,
      'submit_order': true,
      'table_status': 'bill_requested',
    });
    final before = await database.watchHeldBills().first;
    const draftPayload = '{"note":"Unsaved cart","lines":[]}';
    await database.saveCartDraft(
      billId: null,
      operatorId: 'owner',
      profileId: fixture.profileId,
      payload: draftPayload,
    );
    final input = {
      'table_id': 'table',
      'expected_context': fixture.order()['expected_context'],
      'bills': [
        for (final bill in before) {'id': bill.id, 'revision': bill.revision},
      ],
    };
    final result = await authority.execute(
      commandId: 'request_table',
      operatorId: 'owner',
      action: RegisterAction.requestTableBills,
      body: input,
      consumeLocalCart: true,
    );
    expect(jsonRows(result['requested_bills']).map((bill) => bill['id']), [
      'original',
    ]);
    expect(
      await authority.execute(
        commandId: 'request_table',
        operatorId: 'owner',
        action: RegisterAction.requestTableBills,
        body: input,
        consumeLocalCart: true,
      ),
      result,
    );
    expect(
      (await database.cartDraft('owner', fixture.profileId))!.payload,
      draftPayload,
    );
    for (final bill in before.where((bill) => bill.id != 'original')) {
      final unchanged = (await database.heldBill(fixture.profileId, bill.id))!;
      expect(unchanged.payload, bill.payload);
      expect(unchanged.revision, bill.revision);
    }
    final jobs = (await database.select(database.submittedOrderJobs).get())
        .where((job) => job.commandId.startsWith('request_table_print_'));
    expect(jobs, hasLength(1));
    expect(jsonObjectFromString(jobs.single.payload)['request_bill'], isTrue);
  });

  test(
    'updates the active draft revision without removing its contents',
    () async {
      final original = (await database.heldBill(
        fixture.profileId,
        'original',
      ))!;
      final payload = {
        ...jsonObjectFromString(original.payload),
        'bill_revision': original.revision,
        'note': 'Preserve cart contents',
      };
      await database.saveCartDraft(
        operatorId: 'owner',
        profileId: fixture.profileId,
        billId: original.id,
        payload: jsonEncode(payload),
      );
      await authority.execute(
        commandId: 'request_active',
        operatorId: 'owner',
        action: RegisterAction.requestTableBills,
        consumeLocalCart: true,
        body: {
          'table_id': 'table',
          'expected_context': fixture.order()['expected_context'],
          'bills': [
            {'id': original.id, 'revision': original.revision},
          ],
        },
      );
      final draft = (await database.cartDraft('owner', fixture.profileId))!;
      final updated = jsonObjectFromString(draft.payload);
      expect(draft.billId, original.id);
      expect(updated['bill_revision'], original.revision + 1);
      expect(updated['note'], payload['note']);
      expect(updated['lines'], payload['lines']);
    },
  );

  test(
    'table action uses submitted bills and keeps the active bill usable',
    () async {
      final register = fixture.LocalAuthorityRegister(database)
        ..snapshot.value = await database.readSnapshot(fixture.profileId)
        ..installation.value = await database.installation()
        ..operator.value = await database.operatorById('owner');
      register.heldBills.assignAll(await database.watchHeldBills().first);
      final service = register.sales;
      service.resumeBill(register.heldBills.single);
      final table = register.tables.single;
      expect(service.canRequestSubmittedTableBills(table), isTrue);
      expect(await service.requestSubmittedTableBills(table), isTrue);
      expect(service.activeHeldBill, isNotNull);
      expect(service.billRequested, isTrue);
      expect(service.cart.single.quantity, 2);
      expect(service.canRequestSubmittedTableBills(table), isFalse);
      await service.flushCart();
    },
  );

  test(
    'paired acknowledgment refreshes the draft without consuming the cart',
    () async {
      final original = (await database.heldBill(
        fixture.profileId,
        'original',
      ))!;
      final payload = {
        ...jsonObjectFromString(original.payload),
        'bill_revision': 1,
      };
      await database.saveCartDraft(
        operatorId: 'owner',
        profileId: fixture.profileId,
        billId: original.id,
        payload: jsonEncode(payload),
      );
      final body = {
        'table_id': 'table',
        'bills': [
          {'id': original.id, 'revision': original.revision},
        ],
        'expected_context': fixture.order()['expected_context'],
      };
      final command = TillCommand(
        operatorId: 'owner',
        commandId: 'paired_request',
        action: RegisterAction.requestTableBills.name,
        payload: jsonEncode(body),
      );
      await database.into(database.tillCommands).insert(command);
      final result = await send(
        command.commandId,
        body,
        action: RegisterAction.requestTableBills,
      );
      final requested = jsonRows(result['requested_bills'])
          .map(HeldBill.fromJson)
          .toList();
      await database.acknowledgeTillCommand(
        command,
        consumeCart: false,
        requestedBills: requested,
      );
      final draft = (await database.cartDraft('owner', fixture.profileId))!;
      final updated = jsonObjectFromString(draft.payload);
      expect(updated['bill_revision'], 2);
      expect(updated['lines'], payload['lines']);
      expect(await database.tillCommand('owner'), isNull);
      await database.acknowledgeTillCommand(
        command,
        consumeCart: false,
        requestedBills: requested,
      );
      expect(
        (await database.cartDraft('owner', fixture.profileId))!.payload,
        draft.payload,
      );
    },
  );

  test(
    'saves and requests every split bill once, ahead of subsequent payment',
    () async {
      final result = await send('split_request', splitRequest());
      expect(await send('split_request', splitRequest()), result);
      final bills = await database.watchHeldBills().first;
      expect(bills, hasLength(2));
      for (final bill in bills) {
        expect(jsonObjectFromString(bill.payload)['status'], 'bill_requested');
        expect(jsonObjectFromString(bill.payload)['total_minor'], 110);
      }
      final jobs = await database.select(database.submittedOrderJobs).get();
      expect(jobs, hasLength(4));
      expect(
        jsonObjectFromString(jobs[1].payload)['split_operation'],
        isNotNull,
      );
      for (final job in jobs.skip(2)) {
        expect(jsonObjectFromString(job.payload)['request_bill'], isTrue);
        expect(
          jsonObjectFromString(job.payload)['register_command_id'],
          'split_request',
        );
      }
      final original = bills.singleWhere((bill) => bill.id == 'original');
      final saved = jsonObjectFromString(original.payload);
      final pricing = jsonObject(
        jsonObject(jsonObject(saved['quote_context'])['profile'])['config'],
      );
      await send('payment_after_split', {
        ...fixture.order(billId: original.id, revision: original.revision),
        'quote': CartLine.billLines(saved)
            .map((line) => line.quote(pricing))
            .toList(),
        'payments': [
          {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 110},
        ],
      }, action: RegisterAction.checkout);
      final payment = (await database.nextJob())!;
      for (final job in jobs.skip(2)) {
        expect(await database.submittedOrderPrecedesSale(job, payment), isTrue);
      }
    },
  );

  test('store register queues the split before all print requests', () async {
    await database.startStoreAuthority('split_print_epoch', 'Asia/Phnom_Penh');
    await send('store_day', {}, action: RegisterAction.openDay);
    await send('store_shift', {
      'day_id': 'store_day',
    }, action: RegisterAction.openShift);
    final context = jsonObject(
      (await database.readSnapshot(fixture.profileId))!['context'],
    );
    final expected = registerOperatingContext(context, fixture.overnight);
    await send('store_original', {
      ...fixture.order(quantity: 2),
      'expected_context': expected,
      'additional_table_bill': true,
      'submit_order': true,
      'table_status': 'occupied',
    });
    await send('store_split_request', {
      ...splitRequest(),
      'bill_id': 'store_original',
      'expected_context': expected,
    });
    final events = (await database.select(database.storeOperatingEvents).get())
        .skip(3)
        .toList();
    expect(events.map((event) => event.kind), [
      'split_bill',
      'submit_sale',
      'submit_sale',
    ]);
    for (final event in events.skip(1)) {
      expect(
        jsonObjectFromString(event.envelope)['payload']['request_bill'],
        isTrue,
      );
    }
    final bills = (await database.watchHeldBills().first).where(
      (bill) => bill.id != 'original',
    );
    expect(
      bills.every(
        (bill) =>
            jsonObjectFromString(bill.payload)['status'] == 'bill_requested',
      ),
      isTrue,
    );
  });

  for (final unchanged in [false, true]) {
    test(
      'requests table bills, excluding read-only and closed bills (unchanged: $unchanged)',
      () async {
        await send('other', {
          ...fixture.order(),
          'additional_table_bill': true,
          'submit_order': true,
          'table_status': 'occupied',
        });
        await send('read_only', {
          ...fixture.order(),
          'additional_table_bill': true,
          'submit_order': true,
          'table_status': 'bill_requested',
        });
        final readOnly = (await database.heldBill(
          fixture.profileId,
          'read_only',
        ))!;
        await send('table_request', {
          'bill_id': 'original',
          'bill_revision': 1,
          'expected_context': fixture.order()['expected_context'],
          'request_bill': true,
          'table_split': {
            'bills': [
              {'id': 'original', 'revision': 1},
              {'id': 'other', 'revision': 1},
            ],
            'parts': unchanged
                ? [
                    [2000, 0],
                    [0, 1000],
                  ]
                : [
                    [1000, 1000],
                    [0, 0],
                    [1000, 0],
                  ],
          },
        });
        final bills = await database.watchHeldBills().first;
        expect(bills, hasLength(3));
        expect(
          bills.every(
            (bill) =>
                jsonObjectFromString(bill.payload)['status'] ==
                'bill_requested',
          ),
          isTrue,
        );
        final preserved = bills.singleWhere((bill) => bill.id == readOnly.id);
        expect(preserved.revision, readOnly.revision);
        expect(preserved.payload, readOnly.payload);
        final jobs = (await database.select(database.submittedOrderJobs).get())
            .where((job) => job.commandId.startsWith('table_request_print_'))
            .toList();
        expect(jobs, hasLength(2));
        expect(jobs.any((job) => job.saleId == readOnly.id), isFalse);
        if (!unchanged) {
          expect(jobs.any((job) => job.saleId == 'other'), isFalse);
        }
      },
    );
  }

  test(
    'rolls back split and print requests if a later request fails',
    () async {
      final original = (await database.heldBill(
        fixture.profileId,
        'original',
      ))!;
      await database.customStatement('''
      CREATE TRIGGER fail_second_request BEFORE UPDATE ON held_bills
      WHEN NEW.id <> 'original' AND json_extract(NEW.payload, '\$.status') = 'bill_requested'
      BEGIN SELECT RAISE(ABORT, 'test print failure'); END
    ''');
      await expectLater(
        send('failed_request', splitRequest()),
        throwsA(anything),
      );
      final remaining = (await database.watchHeldBills().first).single;
      expect(remaining.id, original.id);
      expect(remaining.payload, original.payload);
      expect(remaining.revision, original.revision);
      expect(
        await database.select(database.submittedOrderJobs).get(),
        hasLength(1),
      );
    },
  );
}
