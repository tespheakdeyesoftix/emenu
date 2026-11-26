import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_status_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

HeldBill savedBill(String id, String status, {String table = 'U07'}) =>
    HeldBill(
      id: id,
      profileId: 'front',
      tableId: table,
      payload: jsonEncode({'status': status}),
      revision: 1,
      updatedAt: DateTime.utc(2026, 11, 26),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RegisterController register;
  setUp(() {
    final database = RegisterDatabase(NativeDatabase.memory());
    register = RegisterController(database);
    addTearDown(database.close);
  });

  test('requested bill makes a mixed table green regardless of bill order', () {
    final bills = [
      savedBill('submitted', 'submitted'),
      savedBill('requested', 'bill_requested'),
    ];
    for (final order in [bills, bills.reversed.toList()]) {
      register.heldBills.assignAll(order);
      final status = register.sales.tableStatus({'id': 'U07'});
      expect(status, 'bill_requested');
      expect(
        tableStatusColor(status, {'bill_requested': '#00B050'}),
        const Color(0xff00b050),
      );
    }
  });

  test('hold wins over requested and submitted bills from either source', () {
    register.heldBills.add(savedBill('submitted', 'submitted'));
    expect(
      register.sales.tableStatus({
        'id': 'U07',
        'pending_sales': [
          {'id': 'requested', 'status': 'bill_requested'},
          {'id': 'held', 'status': 'hold'},
        ],
      }),
      'hold',
    );
    register.heldBills.add(savedBill('local-hold', 'hold'));
    expect(
      register.sales.tableStatus({
        'id': 'U07',
        'pending_sales': [
          {'id': 'requested', 'status': 'bill_requested'},
        ],
      }),
      'hold',
    );
  });

  test('requested remote bill outranks a submitted local bill', () {
    register.heldBills.assignAll([
      savedBill('submitted', 'submitted'),
      savedBill('other-table-hold', 'hold', table: 'U08'),
    ]);
    expect(
      register.sales.tableStatus({
        'id': 'U07',
        'pending_sales': [
          {'id': 'requested', 'status': 'bill_requested'},
        ],
      }),
      'bill_requested',
    );
    expect(register.sales.tableStatus({'id': 'U07'}), 'occupied');
    register.heldBills.clear();
    expect(register.sales.tableStatus({'id': 'U07'}), 'vacant');
  });
}
