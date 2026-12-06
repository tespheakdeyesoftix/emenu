import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_history_scope.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_sync.dart';
import 'package:emenu_pos/features/shifts/bill_sync_recovery.dart';
import 'package:emenu_pos/features/shifts/widgets/bill_sync_review_dialog.dart';
import 'package:emenu_pos/ui/shift_pending_bills.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const operating = {
  'working_day_id': 'day',
  'shift_id': 'shift',
  'business_date': '2026-12-03',
};
const line = {
  'product_id': 'tea',
  'product_name': 'Tea',
  'quantity': 1,
  'unit_price_minor': 350,
  'subtotal_minor': 350,
  'tax_minor': 0,
  'total_minor': 350,
  'modifier_ids': <String>[],
  'modifiers': <Json>[],
};
const draft = {
  'expected_context': operating,
  'table_id': 'B4',
  'expected_total_minor': 350,
  'lines': [line],
};
const server = {
  'id': 'bill',
  'business_id': 'cafe',
  'profile_id': 'pos',
  'branch_id': 'branch',
  'working_day_id': 'day',
  'business_date': '2026-12-03',
  'table_id': 'B4',
  'currency': 'USD',
  'status': 'submitted',
  'revision': 3,
  'secondary_exchange_rate': '4000',
  'total_minor': 350,
  'tax_mode': 'disabled',
  'tax_rate_bps': 0,
  'lines': [line],
  'payments': <Json>[],
};
const payment = {
  'currency': 'USD',
  'amount_minor': 350,
  'payment_type_id': 'cash',
};

class _Register extends RegisterController {
  _Register() : super(RegisterDatabase(NativeDatabase.memory())) {
    installation.value = const RegisterInstallation(
      id: 1,
      apiOrigin: 'https://test.invalid',
      businessSlug: 'cafe',
      businessId: 'cafe',
      branchId: 'branch',
      profileId: 'pos',
    );
    operator.value = const RegisterOperator(
      id: 'm',
      email: 'm@example.test',
      role: 'owner',
      displayName: 'M',
      failedPins: 0,
      accessRevoked: false,
    );
    snapshot.value = {
      'context': <String, dynamic>{
        'business': {'currency': 'USD'},
        'working_day': {'id': 'day', 'business_date': '2026-12-03'},
        'cashier_shift': {'id': 'shift'},
        'profile': {'config': <String, dynamic>{}},
        'capabilities': {'additional_table_bills': true},
      },
      'catalog': {'products': []},
    };
    online.value = true;
  }
  List<Json> tablesNow = [];
  Map<String, Json> bills = {};
  Map<String, PosApiError> billErrors = {};
  Json? activeSales;
  @override
  Future<Json> readSalesHistory(
    String operatorId, {
    int? serverPage,
    String? saleId,
  }) async {
    if (billErrors[saleId] case final error?) throw error;
    final bill = bills[saleId];
    if (bill == null) throw const PosApiError(404, 'NOT_FOUND', 'Missing');
    return jsonObjectFromString(jsonEncode(bill));
  }

  @override
  Future<Json> readFilteredSalesHistory(
    String operatorId,
    HistorySelection? selection, {
    int? serverPage,
    List<String>? ids,
  }) async {
    expect(operatorId, 'm');
    expect(selection, isNull);
    expect(serverPage, 1);
    expect(ids, ['bill']);
    return activeSales ?? const {};
  }

  @override
  Future<List<Json>> readTablesForSyncReview(
    String actorId,
    String profileId,
  ) async => tablesNow;
  @override
  void wakeSaleSync() {}
}

Future<BillSyncRecovery> _order(_Register r, String error) async {
  final db = r.database;
  await db.holdBill(
    id: 'bill',
    profileId: 'pos',
    tableId: 'B4',
    workingDayId: 'day',
    payload: {
      'status': 'submitted',
      'currency': 'USD',
      'total_minor': 350,
      'operating_context': operating,
      'print_lines': [line],
      'lines': [line],
    },
  );
  await db.queueSubmittedOrder(
    commandId: 'send-1234',
    saleId: 'bill',
    profileId: 'pos',
    operatorId: 'm',
    payload: draft,
  );
  await db.failSubmittedOrder(
    (await db.nextSubmittedOrder())!,
    PosApiError(409, error, 'Conflict'),
    null,
  );
  return BillSyncRecovery(r, (await db.pendingBillJobs('pos').get()).single);
}

Future<BillSyncRecovery> _checkout(_Register r) async {
  final db = r.database;
  await db.queueSale(
    id: 'bill',
    profileId: 'pos',
    operatorId: 'm',
    total: 350,
    currency: 'USD',
    request: {
      'checkout_sync_id': 'original',
      'bill_requested': true,
      'submitted_order': true,
      'draft': {...draft, 'hosted_revision': 1},
      'exchange_rate': '4000',
      'quote': [line],
      'payments': [payment],
    },
  );
  await db.recordSyncFailure(
    (await db.nextJob())!,
    const PosApiError(409, 'BILL_CHANGED', 'Changed'),
    null,
  );
  return BillSyncRecovery(r, (await db.pendingBillJobs('pos').get()).single);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Register r;
  setUp(() {
    r = _Register();
  });
  tearDown(() => r.database.close());

  test('send all preserves conflicts and rechecking a released table queues only its original job', () async {
    final recovery = await _order(r, 'TABLE_OCCUPIED');
    r.bills['other'] = {...server, 'id': 'other'};
    r.tablesNow = [
      {'id': 'B4', 'status': 'occupied', 'open_sale_id': 'other'},
    ];
    final occupied = await recovery.inspect();
    expect(occupied.tableBills.single['lines'], [line]);
    await r.database.retryPendingBills('pos');
    expect(await r.database.nextSubmittedOrder(), isNull);
    r.tablesNow = [
      {'id': 'B4', 'status': 'available'},
    ];
    await expectLater(
      recovery.apply(occupied, BillRecoveryAction.separate),
      throwsFormatException,
    );
    final free = await recovery.inspect();
    expect(free.action, BillRecoveryAction.retry);
    await recovery.apply(free, BillRecoveryAction.retry);
    final queued = (await r.database.nextSubmittedOrder())!;
    expect(queued.commandId, 'send-1234');
    expect(jsonObjectFromString(queued.payload), draft);
  });

  test(
    'an unavailable lookup keeps an exact retry and the table summary',
    () async {
      final recovery = await _order(r, 'TABLE_OCCUPIED');
      r.billErrors['bill'] = const PosApiError(
        500,
        'INTERNAL_ERROR',
        'Unavailable',
        requestId: 'request-1234',
      );
      r.tablesNow = [
        {
          'id': 'B4',
          'status': 'occupied',
          'open_sale_id': 'other',
          'pending_sales': [
            {...server, 'id': 'other'},
          ],
        },
      ];

      final review = await recovery.inspect();
      expect(review.action, BillRecoveryAction.retryOriginal);
      expect(review.lookupError?.requestId, 'request-1234');
      expect(review.tableBills.single['id'], 'other');
      expect(review.canArchiveDuplicate, isFalse);
      await recovery.apply(review, BillRecoveryAction.retryOriginal);
      final queued = (await r.database.nextSubmittedOrder())!;
      expect(queued.commandId, 'send-1234');
      expect(jsonObjectFromString(queued.payload), draft);
    },
  );

  test('a paid store bill can upload separately with its original sequence and tender', () async {
    final db = r.database;
    (r.snapshot.value!['context'] as Json)['store_operations'] = true;
    await db.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
    await db.queueSale(
      id: 'bill',
      profileId: 'pos',
      operatorId: 'm',
      total: 350,
      currency: 'USD',
      request: {
        'draft': draft,
        'register_command_id': 'saved-checkout',
        'payments': [payment],
      },
    );
    final payload = {
      ...draft,
      'document_claim': {'range_id': 'reserved', 'ordinal': 33},
      'payments': [payment],
    };
    await db.appendStoreEvent(
      store: (await db.storeOperatingState())!,
      commandId: 'saved-checkout',
      resourceId: 'bill',
      operatorId: 'm',
      operatorName: 'M',
      kind: 'checkout',
      occurredAt: DateTime.utc(2026, 12, 3),
      settings: {},
      payload: payload,
      activity: {},
      profileId: 'pos',
    );
    await db.failStoreEvent(
      (await db.nextStoreEvent())!,
      const PosApiError(409, 'TABLE_OCCUPIED', 'Occupied'),
      null,
    );
    final original = (await db.nextStoreEvent())!;
    final sale = await db.sale('bill');
    r.billErrors['other'] = const PosApiError(
      500,
      'INTERNAL_ERROR',
      'Unavailable',
    );
    r.tablesNow = [
      {
        'id': 'B4',
        'status': 'occupied',
        'open_sale_id': 'other',
        'pending_sales': [
          {...server, 'id': 'other'},
        ],
      },
    ];
    final recovery = BillSyncRecovery(
      r,
      (await db.pendingBillJobs('pos').get()).single,
    );
    final review = await recovery.inspect();
    expect(review.action, BillRecoveryAction.separate);
    expect(review.canArchiveDuplicate, isFalse);
    await recovery.apply(review, BillRecoveryAction.separate);

    final queued = (await db.nextStoreEvent())!;
    expect(queued.status, 'pending');
    expect(queued.commandId, original.commandId);
    expect(queued.sequence, original.sequence);
    expect(jsonObjectFromString(queued.envelope), {
      ...jsonObjectFromString(original.envelope),
      'payload': {...payload, 'additional_table_bill': true},
    });
    expect((await db.sale('bill')).request, sale.request);
    final audit = await db
        .customSelect('SELECT evidence FROM order_sync_reconciliations')
        .getSingle();
    expect(
      jsonObjectFromString(audit.read<String>('evidence'))['event']['envelope'],
      original.envelope,
    );
  });

  test('a paid bill can requeue its earlier submission when only the compact lookup works', () async {
    final db = r.database;
    (r.snapshot.value!['context'] as Json)['store_operations'] = true;
    await db.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
    const paid = {
      ...draft,
      'total_minor': 6900,
      'document_number': 'INV-0033',
      'document_claim': {'range_id': 'range', 'ordinal': 33},
      'payments': [
        {'payment_type_id': 'cash', 'currency': 'USD', 'amount_minor': 6900},
      ],
    };
    const reopened = {'checkout_command': 'initial-payment'};
    final repaid = {...paid}..remove('document_claim');
    final entries = [
      ('saved-order', 'submit_sale', {...draft, 'total_minor': 6900}),
      ('initial-payment', 'checkout', paid),
      ('reopen', 'reopen_sale', reopened),
      ('final-payment', 'checkout', repaid),
    ];
    await db.queueSale(
      id: 'bill',
      profileId: 'pos',
      operatorId: 'm',
      total: 6900,
      currency: 'USD',
      request: {
        'draft': draft,
        'register_command_id': 'final-payment',
        'payments': paid['payments'],
      },
    );
    for (final (command, kind, payload) in entries) {
      await db.appendStoreEvent(
        store: (await db.storeOperatingState())!,
        commandId: command,
        resourceId: 'bill',
        operatorId: 'm',
        operatorName: 'M',
        kind: kind,
        occurredAt: DateTime.utc(2026, 12, 3),
        settings: {},
        payload: payload,
        activity: {},
        profileId: 'pos',
      );
    }
    await db.failStoreEvent(
      (await db.nextStoreEvent())!,
      const PosApiError(409, 'TABLE_OCCUPIED', 'Occupied'),
      null,
    );
    r.billErrors['bill'] = const PosApiError(
      500,
      'INTERNAL_ERROR',
      'Full details unavailable',
    );
    final other = {...server, 'id': 'other', 'total_minor': 450};
    r.tablesNow = [
      {
        'id': 'B4',
        'status': 'occupied',
        'open_sale_id': 'other',
        'pending_sales': [other],
      },
    ];
    r.activeSales = {
      'history_scope': {'profile_id': 'pos', 'kind': 'shift', 'id': 'shift'},
      'history_ids': ['bill'],
      'sales': [],
      'has_more': false,
    };
    final recovery = BillSyncRecovery(
      r,
      (await db.pendingBillJobs('pos').get()).firstWhere(
        (job) => job['job_id'] == 'saved-order',
      ),
    );
    final review = await recovery.inspect();
    expect(review.action, BillRecoveryAction.separate);
    expect(review.closedStoreBill, isTrue);
    expect(review.local['payments'], paid['payments']);
    expect(review.tableBills.single['total_minor'], 450);

    final compact = r.activeSales!;
    for (final lookup in [
      {
        ...compact,
        'sales': [server],
      },
      {...compact, 'history_scope': null},
    ]) {
      r.activeSales = lookup;
      await expectLater(
        recovery.apply(review, BillRecoveryAction.separate),
        throwsFormatException,
      );
      expect((await db.nextStoreEvent())?.status, 'attention');
    }
    r.activeSales = compact;
    await recovery.apply(review, BillRecoveryAction.separate);

    var sent = 0;
    final api = PosApi(
      'https://test.invalid',
      client: MockClient((request) async {
        if (request.url.path.endsWith('/context')) {
          return http.Response(
            '{"capabilities":{"order_line_history":true}}',
            200,
          );
        }
        expect(request.url.path, endsWith('/store-operations'));
        final (command, kind, payload) = entries[sent++];
        final operation = jsonObjectFromString(request.body);
        expect(request.headers['idempotency-key'], command);
        expect(operation['sequence'], sent);
        expect(operation['resource_id'], 'bill');
        expect(operation['payload'], {
          ...payload,
          if (sent == 1) 'additional_table_bill': true,
        });
        return http.Response(
          jsonEncode({
            'id': 'bill',
            'status': kind == 'checkout' ? 'paid' : 'submitted',
          }),
          201,
        );
      }),
    );
    addTearDown(api.close);
    await SaleSync(db, api, (_, _, operation) => operation('token')).wake();
    expect(sent, entries.length);
    expect(await db.nextStoreEvent(), isNull);
    expect((await db.sale('bill')).settlement, isNotNull);
  });

  test(
    'a store print-bill conflict uploads the same numbered bill separately',
    () async {
      final db = r.database;
      (r.snapshot.value!['context'] as Json)['store_operations'] = true;
      await db.startStoreAuthority('epoch', 'Asia/Phnom_Penh');
      await db.holdBill(
        id: 'bill',
        profileId: 'pos',
        tableId: 'B4',
        workingDayId: 'day',
        payload: {'document_number': 'INV-0033', 'status': 'bill_requested'},
      );
      final payload = {
        ...draft,
        'request_bill': true,
        'document_number': 'INV-0033',
        'document_claim': {'range_id': 'reserved', 'ordinal': 33},
      };
      await db.appendStoreEvent(
        store: (await db.storeOperatingState())!,
        commandId: 'offline-request',
        resourceId: 'bill',
        operatorId: 'm',
        operatorName: 'M',
        kind: 'submit_sale',
        occurredAt: DateTime.utc(2026, 12, 3),
        settings: {},
        payload: payload,
        activity: {},
        profileId: 'pos',
      );
      await db.failStoreEvent(
        (await db.nextStoreEvent())!,
        const PosApiError(409, 'TABLE_OCCUPIED', 'Occupied'),
        null,
      );
      r.bills['other'] = {...server, 'id': 'other'};
      r.tablesNow = [
        {'id': 'B4', 'status': 'occupied', 'open_sale_id': 'other'},
      ];
      final recovery = BillSyncRecovery(
        r,
        (await db.pendingBillJobs('pos').get()).single,
      );
      final review = await recovery.inspect();
      expect(review.action, BillRecoveryAction.separate);

      r.bills['bill'] = server;
      await expectLater(
        recovery.apply(review, BillRecoveryAction.separate),
        throwsFormatException,
      );
      expect((await db.nextStoreEvent())?.status, 'attention');
      r.bills.remove('bill');
      await recovery.apply(review, BillRecoveryAction.separate);
      final api = PosApi(
        'https://test.invalid',
        client: MockClient((request) async {
          if (request.url.path.endsWith('/context')) {
            return http.Response(
              '{"capabilities":{"order_line_history":true}}',
              200,
            );
          }
          expect(request.url.path, endsWith('/store-operations'));
          expect(request.headers['idempotency-key'], 'offline-request');
          final sent = jsonObjectFromString(request.body);
          expect(sent['sequence'], 1);
          expect(sent['payload'], {...payload, 'additional_table_bill': true});
          return http.Response('{"id":"bill","status":"bill_requested"}', 201);
        }),
      );
      addTearDown(api.close);
      await SaleSync(db, api, (_, _, operation) => operation('token')).wake();
      expect(await db.nextStoreEvent(), isNull);
      final held = (await db.heldBill('pos', 'bill'))!;
      expect(held.revision, 1);
      expect(jsonObjectFromString(held.payload)['document_number'], 'INV-0033');
      expect(
        jsonObjectFromString(held.payload)['additional_table_bill'],
        isTrue,
      );
    },
  );

  for (final action in [
    BillRecoveryAction.separate,
    BillRecoveryAction.archiveDuplicate,
  ]) {
    test(
      'occupied table review applies only the confirmed choice ${action.name}',
      () async {
        final recovery = await _order(r, 'TABLE_OCCUPIED');
        r.bills['other'] = {...server, 'id': 'other'};
        r.tablesNow = [
          {'id': 'B4', 'status': 'occupied', 'open_sale_id': 'other'},
        ];
        final review = await recovery.inspect();
        expect(review.canArchiveDuplicate, true);
        expect(review.action, BillRecoveryAction.separate);
        await recovery.apply(review, action);
        final archive = await r.database
            .customSelect('SELECT evidence FROM order_sync_reconciliations')
            .getSingle();
        expect(
          jsonObjectFromString(archive.read<String>('evidence'))['operator_id'],
          'm',
        );
        if (action == BillRecoveryAction.separate) {
          expect(
            jsonObjectFromString(
              (await r.database.nextSubmittedOrder())!.payload,
            ),
            {...draft, 'additional_table_bill': true},
          );
        } else {
          expect(await r.database.pendingBillJobs('pos').get(), isEmpty);
          expect(
            jsonObjectFromString(
              (await r.database.select(r.database.discardedBills).getSingle())
                  .payload,
            )['duplicate_of'],
            'other',
          );
        }
        expect(r.bills['other'], {...server, 'id': 'other'});
        await expectLater(
          recovery.apply(review, action),
          throwsFormatException,
        );
      },
    );
  }

  test('reload checks the reviewed revision and archives the replaced unpaid order', () async {
    final recovery = await _order(r, 'BILL_CHANGED');
    r.bills['bill'] = server;
    final review = await recovery.inspect();
    expect(review.action, BillRecoveryAction.reload);
    r.bills['bill'] = {...server, 'revision': 4};
    await expectLater(
      recovery.apply(review, BillRecoveryAction.reload),
      throwsFormatException,
    );
    expect(await r.database.pendingBillJobs('pos').get(), hasLength(1));
    await recovery.apply(await recovery.inspect(), BillRecoveryAction.reload);
    final held = (await r.database.heldBill('pos', 'bill'))!;
    expect(jsonObjectFromString(held.payload)['hosted_revision'], 4);
    expect(held.revision, 2);
    expect(await r.database.pendingBillJobs('pos').get(), isEmpty);
  });

  test('only a matching unpaid server quote receives the original checkout and payment key', () async {
    final recovery = await _checkout(r);
    final original = await r.database.sale('bill');
    r.bills['bill'] = {
      ...server,
      'status': 'paid',
      'payments': [payment],
    };
    expect((await recovery.inspect()).action, isNull);
    r.bills['bill'] = {
      ...server,
      'status': 'bill_requested',
      'lines': [
        {...line, 'product_id': 'coffee'},
      ],
    };
    expect((await recovery.inspect()).action, isNull);
    final matching = {...server, 'status': 'bill_requested'};
    r.bills['bill'] = matching;
    final review = await recovery.inspect();
    expect(review.action, BillRecoveryAction.payment);
    await recovery.apply(review, BillRecoveryAction.payment);
    final calls = <String>[];
    final api = PosApi(
      'https://example.test',
      client: MockClient((req) async {
        calls.add(req.url.path);
        if (req.url.path.endsWith('/context')) {
          return http.Response(
            jsonEncode({
              'profile': {'id': 'pos'},
              'operator': {'id': 'm'},
              'capabilities': {
                'sale_context_guard': true,
                'order_line_history': true,
              },
            }),
            200,
          );
        }
        expect(req.url.path, endsWith('/sales/bill/checkout'));
        expect(req.headers['idempotency-key'], 'original_checkout');
        final sent = jsonObjectFromString(req.body);
        expect(sent['revision'], 3);
        expect(sent['payments'], [payment]);
        return http.Response(
          jsonEncode({
            ...matching,
            'status': 'paid',
            'payments': [payment],
          }),
          200,
        );
      }),
    );
    addTearDown(api.close);
    await SaleSync(r.database, api, (_, _, op) => op('token')).wake();
    expect(calls.length, 2);
    expect((await r.database.sale('bill')).request, original.request);
    expect(await r.database.pendingBillJobs('pos').get(), isEmpty);
  });

  test('a change under review blocks later uploads on that bill but other bills can proceed', () async {
    await _order(r, 'BILL_CHANGED');
    final db = r.database;
    await db.queueSale(
      id: 'bill',
      profileId: 'pos',
      operatorId: 'm',
      heldRevision: 1,
      total: 350,
      currency: 'USD',
      request: {
        'submitted_order': true,
        'draft': draft,
        'quote': [line],
        'payments': [payment],
        'exchange_rate': '4000',
      },
    );
    expect(await db.nextJob(), isNull);
    r.bills['bill'] = server;
    final review = BillSyncRecovery(
      r,
      (await db.pendingBillJobs('pos').get()).firstWhere(
        (row) => row['source'] == 'order',
      ),
    );
    final evidence = await review.inspect();
    expect(evidence.action, BillRecoveryAction.payment);
    await db.queueSubmittedOrder(
      commandId: 'later-command',
      saleId: 'bill',
      profileId: 'pos',
      operatorId: 'm',
      payload: draft,
    );
    await db.queueSubmittedOrder(
      commandId: 'independent',
      saleId: 'other',
      profileId: 'pos',
      operatorId: 'm',
      payload: draft,
    );
    expect((await db.nextSubmittedOrder())?.commandId, 'independent');
    await db.queueSale(
      id: 'independent-payment',
      profileId: 'pos',
      operatorId: 'm',
      total: 350,
      currency: 'USD',
      request: {'draft': draft},
    );
    expect((await db.nextJob())?.saleId, 'independent-payment');
    await expectLater(
      review.apply(evidence, BillRecoveryAction.payment),
      throwsFormatException,
    );
  });

  test(
    'a verified final order and its queued checkout recover together',
    () async {
      await _order(r, 'BILL_CHANGED');
      final db = r.database;
      await db.queueSale(
        id: 'bill',
        profileId: 'pos',
        operatorId: 'm',
        heldRevision: 1,
        total: 350,
        currency: 'USD',
        request: {
          'submitted_order': true,
          'draft': {...draft, 'document_number': 'INV-1'},
          'quote': [line],
          'payments': [payment],
          'exchange_rate': '4000',
        },
      );
      r.bills['bill'] = server;
      final review = BillSyncRecovery(
        r,
        (await db.pendingBillJobs('pos').get()).firstWhere(
          (row) => row['source'] == 'order',
        ),
      );
      await review.apply(await review.inspect(), BillRecoveryAction.payment);
      expect((await db.nextJob())?.saleId, 'bill');
      expect(
        (await db.pendingBillJobs('pos').get()).single['source'],
        'payment',
      );
      expect((await db.select(db.discardedBills).get()), isEmpty);
    },
  );

  testWidgets(
    'Bills to send opens guided review and requires explicit confirmation',
    (tester) async {
      const job = {
        'bill_id': 'bill',
        'job_id': 'send',
        'status': 'attention',
        'last_error': 'BILL_CHANGED',
        'actionable': 1,
        'attempts': 1,
        'source': 'order',
        'shift_id': 'shift',
        'kind': 'submit_sale',
      };
      var applied = 0;
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ShiftPendingBills(
                jobs: const [job],
                failed: false,
                online: true,
                shiftId: 'shift',
                allShifts: false,
                currency: 'USD',
                timestamp: (_) => '',
                onScopeChanged: (_) {},
                onSend: (_, _) async =>
                    fail('Conflict cannot be retried without review'),
                onRefresh: () async {},
                onReview: (j) => showDialog<void>(
                  context: ctx,
                  builder: (_) => BillSyncReviewDialog(
                    job: j,
                    inspect: () async => const BillSyncReview(
                      job,
                      server,
                      server,
                      'sync_review_reload_hint',
                      action: BillRecoveryAction.reload,
                    ),
                    apply: (_, _) async {
                      applied++;
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Send all'))
            .enabled,
        false,
      );
      await tester.tap(find.text('Review issue'));
      await tester.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, 'Use server bill');
      expect(tester.widget<FilledButton>(button).enabled, false);
      await tester.ensureVisible(find.byType(CheckboxListTile));
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(applied, 1);
    },
  );

  testWidgets(
    'a server lookup failure lets the cashier retry or leave queued',
    (tester) async {
      const job = {
        'bill_id': 'bill',
        'last_error': 'TABLE_OCCUPIED',
        'source': 'store',
      };
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => BillSyncReviewDialog(
                    job: job,
                    inspect: () async => const BillSyncReview(
                      job,
                      server,
                      null,
                      'sync_review_lookup_unavailable',
                      action: BillRecoveryAction.retryOriginal,
                      lookupError: PosApiError(
                        500,
                        'INTERNAL_ERROR',
                        'Unavailable',
                      ),
                    ),
                    apply: (_, _) async =>
                        fail('Leaving queued must preserve the entry'),
                  ),
                ),
                child: const Text('Open review'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open review'));
      await tester.pumpAndSettle();
      expect(find.text('Retry saved entry'), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
      expect(find.text('INTERNAL_ERROR'), findsNothing);
      await tester.tap(find.text('Leave queued'));
      await tester.pumpAndSettle();
      expect(find.text('Retry saved entry'), findsNothing);
    },
  );
}
