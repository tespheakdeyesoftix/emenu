// Run only against a consistent backup first:
// flutter test tool/reconcile_closed_orders_test.dart
//   --dart-define=RECOVERY_DB=<backup path> --dart-define=RECOVERY_BILL=<bill id>
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reconcile a verified closed merged order without changing business records', () async {
    const path = String.fromEnvironment('RECOVERY_DB');
    const bill = String.fromEnvironment('RECOVERY_BILL');
    expect(path, isNotEmpty);
    expect(bill, isNotEmpty);
    expect(File(path).existsSync(), isTrue);
    final db = RegisterDatabase(NativeDatabase(File(path)));
    addTearDown(db.close);
    await db.transaction(() async {
      final names =
          (await db
                  .customSelect(
                    "SELECT name FROM sqlite_master WHERE type='table'",
                  )
                  .get())
              .map((r) => r.read<String>('name'))
              .where(
                (name) =>
                    name != 'submitted_order_jobs' &&
                    name != 'order_sync_reconciliations' &&
                    !name.startsWith('sqlite_'),
              )
              .toList();
      Future<Map<String, String>> snapshot() async => {
        for (final name in names)
          name: jsonEncode(
            (await db.customSelect('SELECT * FROM "$name"').get())
                .map((r) => r.data)
                .toList(),
          ),
      };
      final before = await snapshot();
      final recovered = await db.reconcileClosedMergedOrders(billId: bill);
      expect(recovered, hasLength(1));
      expect(
        await snapshot(),
        before,
        reason:
            'Every other business record must remain byte-for-byte unchanged.',
      );
      expect(await db.reconcileClosedMergedOrders(billId: bill), isEmpty);
      expect(
        (await db.customSelect('PRAGMA integrity_check').getSingle())
            .data
            .values
            .single,
        'ok',
      );
      debugPrint(
        'Reconciled ${recovered.single}; all other business records unchanged; SQLite integrity OK.',
      );
    });
  });
}
