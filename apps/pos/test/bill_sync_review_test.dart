import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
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
      'context': {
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
  @override
  Future<Json> readSalesHistory(
    String operatorId, {
    int? serverPage,
    String? saleId,
  }) async {
    final bill = bills[saleId];
    if (bill == null) throw const PosApiError(404, 'NOT_FOUND', 'Missing');
    return jsonObjectFromString(jsonEncode(bill));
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
}
