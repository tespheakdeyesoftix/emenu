import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/sales/sale/sale_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

const operating = {
  'shift_id': 'shift',
  'working_day_id': 'day',
  'business_date': '2026-11-19',
};
const ordered = {
  'line_key': 'line',
  'product_id': 'coffee',
  'portion_id': null,
  'modifier_ids': <String>[],
  'quantity': 1,
  'order_session': 'source',
  'ordered_at': '2026-11-19T08:00:00Z',
  'ordered_by': 'cashier',
};

Future<RegisterDatabase> fixture({
  void Function(Json receipt)? alter,
  bool synced = true,
}) async {
  final db = RegisterDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await db.queueSubmittedOrder(
    commandId: 'old-update',
    saleId: 'source',
    profileId: 'profile',
    operatorId: 'cashier',
    payload: {
      'lines': [ordered],
      'expected_total_minor': 100,
      'expected_context': operating,
    },
  );
  await db.failSubmittedOrder(
    (await db.nextSubmittedOrder())!,
    const PosApiError(409, 'BILL_CLOSED', 'Closed'),
    null,
  );
  await db
      .into(db.discardedBills)
      .insert(
        DiscardedBillsCompanion.insert(
          id: 'merge',
          profileId: 'profile',
          billId: 'source',
          businessDate: '2026-11-19',
          operatorName: 'Cashier',
          discardedAt: DateTime.utc(2026, 11, 19),
          payload: jsonEncode({
            'merged_into_bill_id': 'target',
            'operating_context': operating,
            'currency': 'USD',
            'total_minor': 100,
            'lines': [ordered],
          }),
        ),
      );
  await db.queueSale(
    id: 'target',
    profileId: 'profile',
    operatorId: 'cashier',
    total: 50,
    currency: 'USD',
    request: {
      'draft': {
        'expected_context': operating,
        'lines': [
          {...ordered, 'quantity': .5},
        ],
        'voided_lines': [
          {
            'line_key': 'void',
            'source_line_key': 'line',
            'quantity': .5,
            'void_reason': 'guest left',
          },
        ],
      },
    },
  );
  final receipt = <String, dynamic>{
    'id': 'target',
    'profile_id': 'profile',
    'status': 'paid',
    ...operating,
    'total_minor': 50,
    'currency': 'USD',
    'lines': [
      {...ordered, 'quantity': .5},
    ],
    'voided_lines': [
      {
        ...ordered,
        'line_key': 'void',
        'quantity': .5,
        'void_reason': 'guest left',
      },
    ],
    'payments': [
      {'amount_minor': 50, 'currency': 'USD'},
    ],
  };
  alter?.call(receipt);
  await db.saveSettlement('target', receipt);
  if (!synced) {
    await db
        .update(db.saleOutbox)
        .write(const SaleOutboxCompanion(status: Value('attention')));
  }
  return db;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('sync archives the exact obsolete job and evidence, then unblocks the shift', () async {
    final db = await fixture();
    final original = (await db.select(db.submittedOrderJobs).getSingle())
        .toJson();
    final sale = await db.sale('target');
    expect(await db.hasUnsyncedSales('profile', 'shift_id', 'shift'), isTrue);
    final api = PosApi(
      'https://pos.example.test',
      client: MockClient(
        (_) async => throw StateError(
          'Reconciliation must not submit or charge anything',
        ),
      ),
    );
    addTearDown(api.close);
    final errors = <Object>[];
    final sync = SaleSync(
      db,
      api,
      (_, _, _) async => throw StateError('No server operation needed'),
      onError: errors.add,
    );
    await sync.wake();
    expect(errors, isEmpty);
    expect(await db.hasUnsyncedSales('profile', 'shift_id', 'shift'), isFalse);
    expect(await db.hasUnsentSales(), isFalse);
    final archive = await db
        .customSelect('SELECT * FROM order_sync_reconciliations')
        .getSingle();
    final proof = jsonObjectFromString(archive.read<String>('evidence'));
    expect(proof['job'], original);
    expect(proof['target'], sale.toJson());
    expect((await db.sale('target')).toJson(), sale.toJson());
    expect(await db.select(db.discardedBills).get(), hasLength(1));
    await sync.wake();
    expect(
      await db.customSelect('SELECT * FROM order_sync_reconciliations').get(),
      hasLength(1),
    );
  });

  final mismatches = <String, void Function(Json)>{
    'missing item': (r) => r['lines'] = [],
    'wrong quantity': (r) => r['lines'][0]['quantity'] = .25,
    'wrong product': (r) => r['lines'][0]['product_id'] = 'tea',
    'missing void': (r) => r['voided_lines'] = [],
    'missing void reason': (r) => r['voided_lines'][0]['void_reason'] = '',
    'wrong void reason': (r) => r['voided_lines'][0]['void_reason'] = 'other',
    'wrong order history': (r) => r['lines'][0]['order_session'] = 'other',
    'wrong receipt ID': (r) => r['id'] = 'other',
    'wrong profile': (r) => r['profile_id'] = 'other',
    'wrong shift': (r) => r['shift_id'] = 'other',
    'wrong total': (r) => r['total_minor'] = 75,
    'not paid': (r) => r['status'] = 'submitted',
    'missing payments': (r) => r['payments'] = [],
    'malformed history': (r) => r['lines'] = 'invalid',
  };
  for (final mismatch in mismatches.entries) {
    test('preserves the blocker and all records for ${mismatch.key}', () async {
      final db = await fixture(alter: mismatch.value);
      final before = (await db.select(db.submittedOrderJobs).getSingle())
          .toJson();
      expect(await db.reconcileClosedMergedOrders(), isEmpty);
      expect(
        (await db.select(db.submittedOrderJobs).getSingle()).toJson(),
        before,
      );
      expect(await db.hasUnsyncedSales('profile', 'shift_id', 'shift'), isTrue);
      expect(
        await db.customSelect('SELECT * FROM order_sync_reconciliations').get(),
        isEmpty,
      );
    });
  }
  test('requires a recorded merge and a synced settlement', () async {
    final db = await fixture(synced: false);
    expect(await db.reconcileClosedMergedOrders(), isEmpty);
    await db
        .update(db.saleOutbox)
        .write(const SaleOutboxCompanion(status: Value('synced')));
    await db.delete(db.discardedBills).go();
    expect(await db.reconcileClosedMergedOrders(), isEmpty);
  });

  test('rolls back archival and queue removal together', () async {
    final db = await fixture();
    await db.customStatement(
      "CREATE TRIGGER prevent_recovery BEFORE DELETE ON submitted_order_jobs BEGIN SELECT RAISE(ABORT, 'test failure'); END",
    );
    await expectLater(db.reconcileClosedMergedOrders(), throwsA(anything));
    expect(await db.select(db.submittedOrderJobs).get(), hasLength(1));
    expect(
      await db.customSelect('SELECT * FROM order_sync_reconciliations').get(),
      isEmpty,
    );
  });
}
