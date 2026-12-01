import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/shifts/widgets/close_shift_dialog_widget.dart';
import 'package:emenu_pos/features/shifts/widgets/pending_shift_orders_dialog.dart';
import 'package:emenu_pos/ui/shift_view.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

class _ShiftRegister extends RegisterController {
  _ShiftRegister(super.database, {required bool showClosingAmounts}) {
    installation.value = const RegisterInstallation(
      id: 1,
      apiOrigin: 'https://pos.example.test',
      businessSlug: 'fixture',
      businessId: 'business',
      branchId: 'branch',
      profileId: 'profile',
    );
    online.value = true;
    operator.value = const RegisterOperator(
      id: 'staff',
      email: 'staff@example.test',
      role: 'staff',
      displayName: 'Dara',
      failedPins: 0,
      accessRevoked: false,
    );
    snapshot.value = {
      'context': {
        'capabilities': {'shift_management': true},
        'business': {
          'currency': 'USD',
          'timezone': 'Asia/Phnom_Penh',
          'secondary_exchange_rate': '4000',
        },
        'profile': {
          'name': 'Front register',
          'config': {
            'working_day_enabled': true,
            'cashier_shift_enabled': true,
            'show_cash_float_closing_amount': showClosingAmounts,
          },
        },
        'working_day': {
          'id': 'day',
          'business_date': '2026-11-12',
          'opened_at': '2026-11-12T10:00:00Z',
          'opened_by_name': 'Vanna',
        },
        'cashier_shift': {
          'id': 'shift',
          'opened_at': '2026-11-12T18:00:00Z',
          'opened_by': 'opener',
          'opened_by_name': 'Sophea',
        },
        'payment_types': [
          {'id': 'cash', 'name': 'Cash', 'kind': 'cash', 'currency': 'USD'},
        ],
      },
    };
  }

  static const tender = {
    'payment_type_id': 'cash',
    'payment_type_name': 'Cash',
    'payment_kind': 'cash',
    'currency': 'USD',
  };
  Json? closingInput;
  List<String> pendingIds = [];

  @override
  bool allowsAction(String permission) => true;

  @override
  Future<void> run(
    Future<void> Function() action, {
    bool showLoading = true,
  }) async {
    busy.value = true;
    try {
      await action();
    } finally {
      busy.value = false;
    }
  }

  @override
  Future<bool> operation(String path, Json body) async {
    closingInput = body;
    return false;
  }

  @override
  Future<Json?> shiftPreview(String shiftId) async => {
    'activity_revision': 8,
    'pending_bill_ids': pendingIds,
    'counts': [
      {...tender, 'opening_minor': 1000, 'expected_minor': 1650},
    ],
  };

  @override
  Future<Json> readShiftManagement(Json input) async {
    if (input['kind'] == 'review') {
      final counts = jsonRows((input['count'] as Map)['counts']);
      expect(counts.single['declared_minor'], 1600);
      return {
        'counts': [
          {
            ...tender,
            'opening_minor': 1000,
            'expected_minor': 1650,
            'declared_minor': 1600,
            'variance_minor': -50,
          },
        ],
      };
    }
    return {
      'id': 'shift',
      'base_currency': 'USD',
      'business_date': '2026-11-12',
      'sales': [
        {'currency': 'USD', 'amount_minor': 2185, 'paid_bills': 4},
      ],
      'cash': [
        {'currency': 'KHR', 'kind': 'cash_out', 'amount_minor': 4000},
      ],
      'exchange_rate': '4000',
    };
  }
}

void main() {
  setUpAll(timezones.initializeTimeZones);

  HeldBill pendingBill(
    String id, {
    String profile = 'profile',
    String status = 'hold',
  }) => HeldBill(
    id: id,
    profileId: profile,
    tableId: status == 'hold' ? 'table-1' : null,
    revision: 1,
    updatedAt: DateTime(2026, 11, 12),
    payload: jsonEncode({
      'document_number': 'INV-$id',
      'table_label': status == 'hold' ? 'Table 01' : null,
      'customer_name': 'Walk-in',
      'table_status': status,
      'currency': 'USD',
      'total_minor': 1250,
      'quote_context': {
        'profile': {'config': {}},
        'business': {'currency': 'USD'},
      },
      'lines': [
        const CartLine({'id': 'coffee', 'name': 'Coffee', 'price_minor': 1250})
            .heldSnapshot,
      ],
    }),
  );

  for (final review in [false, true]) {
    testWidgets('pending orders open directly from closing review=$review', (
      tester,
    ) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final controller = _ShiftRegister(db, showClosingAmounts: true);
      await tester.runAsync(
        () => db.into(db.registerOperators).insert(controller.operator.value!),
      );
      controller.pendingIds = ['table-order', 'counter-order', 'remote-order'];
      controller.heldBills.assignAll([
        pendingBill('table-order'),
        pendingBill('counter-order', status: 'bill_requested'),
        pendingBill('other-profile', profile: 'other'),
      ]);
      await tester.binding.setSurfaceSize(
        review ? const Size(390, 844) : const Size(1440, 850),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: Locale(review ? 'km' : 'en'),
          supportedLocales: const [Locale('en'), Locale('km')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: ShiftView(controller)),
        ),
      );
      await tester.runAsync(() async {
        await db.customSelect('SELECT 1').get();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('close_shift'.tr));
      await tester.tap(find.text('close_shift'.tr));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, '16.00');
      if (review) {
        await tester.tap(find.text('shift_review_count'.tr));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('shift_view_orders'.tr));
      await tester.tap(find.text('shift_view_orders'.tr));
      await tester.pumpAndSettle();
      expect(find.text('${'shift_pending_orders'.tr} (3)'), findsOneWidget);
      expect(find.text('INV-table-order'), findsOneWidget);
      expect(find.text('INV-counter-order'), findsOneWidget);
      expect(find.text('INV-other-profile'), findsNothing);
      expect(find.text(r'$12.50'), findsNWidgets(2));
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('pending-order-remote-order')),
        160,
        scrollable: find.descendant(
          of: find.byType(PendingShiftOrdersDialog),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey('pending-order-remote-order')),
      );
      await tester.pumpAndSettle();
      expect(find.text('shift_order_other_register'.tr), findsOneWidget);
      await tester.tap(find.text('close'.tr));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(PendingShiftOrdersDialog),
          matching: find.text('back'.tr),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(CloseShiftDialogWidget), findsOneWidget);
      if (!review) expect(find.text('16.00'), findsOneWidget);
      await tester.tap(find.text('shift_view_orders'.tr));
      await tester.pumpAndSettle();
      final id = review ? 'counter-order' : 'table-order';
      await tester.tap(find.byKey(ValueKey('pending-order-$id')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => controller.sales.flushCart());
      expect(controller.sales.activeBillId, id);
      expect(controller.tab.value, SaleService.sellTab);
      expect(controller.sales.cart.single.name('en'), 'Coffee');
      expect(controller.sales.billRequested, review);
      expect(controller.closingInput, isNull);
      expect(find.byType(CloseShiftDialogWidget), findsNothing);
      expect(find.byType(PendingShiftOrdersDialog), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  test('opening a pending order parks an unsaved table draft and rejects other profiles', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final controller = _ShiftRegister(db, showClosingAmounts: true);
    await db.into(db.registerOperators).insert(controller.operator.value!);
    controller.heldBills.assignAll([
      pendingBill('target', status: 'bill_requested'),
      pendingBill('foreign', profile: 'other'),
    ]);
    controller.sales.tableId.value = 'original-table';
    controller.sales.cart.add(
      const CartLine({
        'id': 'soup',
        'name': 'Unsaved soup',
        'price_minor': 700,
      }),
    );
    await controller.sales.flushCart(persistCurrent: true);
    expect(await controller.sales.openPendingOrder('foreign'), isFalse);
    expect(controller.sales.cart.single.name('en'), 'Unsaved soup');
    expect(await controller.sales.openPendingOrder('target'), isTrue);
    expect(
      await db.parkedTableIds('staff', 'profile'),
      contains('original-table'),
    );
    await controller.sales.flushCart();
    final parked = (await db.select(db.parkedTableDrafts).get()).single;
    final savedLine = CartLine.fromHeldSnapshot(
      jsonRows(jsonObjectFromString(parked.payload)['lines']).single,
    );
    expect(savedLine.name('en'), 'Unsaved soup');
    expect(savedLine.unit, 700);
    expect(controller.sales.activeBillId, 'target');
  });

  test('table and history navigation switch saved orders without rewriting them', () async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final register = _ShiftRegister(db, showClosingAmounts: true);
    final snapshot = register.snapshot.value!;
    snapshot['context']['profile']['config'] = <String, dynamic>{
      ...jsonObject(snapshot['context']['profile']['config']),
      'table_mode': 'required',
    };
    snapshot['tables'] = [
      {'id': 'table-1', 'label': '01'},
      {'id': 'table-2', 'label': '02'},
    ];
    final first = pendingBill('first');
    final second = pendingBill('second').copyWith(tableId: const drift.Value('table-2'));
    await db.into(db.registerOperators).insert(register.operator.value!);
    for (final bill in [first, second]) {
      await db.into(db.heldBills).insert(bill);
      register.heldBills.add(bill);
    }
    register.sales.resumeBill(first);
    register.selectTab(RegisterController.tablesTab);
    await register.sales.openTable('table-2', billId: second.id);
    expect(register.sales.activeBillId, second.id);
    expect(register.tab.value, RegisterController.sellTab);
    register.selectTab(RegisterController.historyTab);
    expect(await register.sales.openHeldBillFromHistory(first), isTrue);
    expect(register.sales.activeBillId, first.id);
    expect(register.tab.value, RegisterController.sellTab);
    await register.sales.flushCart();
    for (final bill in [first, second]) {
      expect(await db.heldBill('profile', bill.id), bill);
    }
  });

  for (final (locale, size) in [
    (const Locale('en'), const Size(1440, 850)),
    (const Locale('km'), const Size(390, 844)),
  ]) {
    for (final showClosingAmounts in [true, false]) {
      testWidgets(
        'shift closing amounts=$showClosingAmounts in ${locale.languageCode} at ${size.width}px',
        (tester) async {
          final database = RegisterDatabase(NativeDatabase.memory());
          addTearDown(database.close);
          final controller = _ShiftRegister(
            database,
            showClosingAmounts: showClosingAmounts,
          );
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));
          await tester.pumpWidget(
            GetMaterialApp(
              translations: PosTranslations(),
              locale: locale,
              supportedLocales: const [Locale('en'), Locale('km')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              home: Scaffold(body: ShiftView(controller)),
            ),
          );
          await tester.runAsync(() async {
            await database.customSelect('SELECT 1').get();
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
          await tester.pump(const Duration(milliseconds: 150));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('working_day'.tr), findsOneWidget);
          expect(find.text('cashier_shift'.tr), findsOneWidget);
          expect(find.text('close_shift'.tr), findsOneWidget);
          expect(
            find.textContaining('Sophea', findRichText: true),
            findsOneWidget,
          );
          if (size.width < 600) {
            await tester.ensureVisible(find.text(r'$21.85').first);
          }
          expect(find.text(r'$21.85'), findsWidgets);
          expect(find.text('shift_expected_drawer'.tr), findsNothing);

          await tester.ensureVisible(find.text('close_shift'.tr));
          await tester.tap(find.text('close_shift'.tr));
          await tester.pumpAndSettle();
          expect(find.text('shift_closing_amount'.tr), findsOneWidget);
          expect(
            find.textContaining(r'$16.50'),
            showClosingAmounts ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('opening_cash'.tr),
            showClosingAmounts ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('shift_variance'.tr),
            showClosingAmounts ? findsOneWidget : findsNothing,
          );
          await tester.enterText(find.byType(EditableText).first, '16.00');
          await tester.tap(find.text('shift_review_count'.tr));
          await tester.pumpAndSettle();
          expect(
            find.textContaining(r'$16.50'),
            showClosingAmounts ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('shift_variance'.tr),
            showClosingAmounts ? findsOneWidget : findsNothing,
          );
          await tester.tap(find.text('close_shift'.tr).last);
          await tester.pumpAndSettle();
          expect(find.text('shift_variance_note_required'.tr), findsOneWidget);
          expect(controller.closingInput, isNull);
          await tester.enterText(
            find.byType(EditableText),
            'Cash short by 0.50',
          );
          await tester.pumpAndSettle();
          expect(find.text('shift_variance_note_required'.tr), findsNothing);
          await tester.tap(find.text('shift_recount'.tr));
          await tester.pumpAndSettle();
          expect(find.text('16.00'), findsOneWidget);
          expect(find.text('Cash short by 0.50'), findsOneWidget);
          await tester.tap(find.text('shift_review_count'.tr));
          await tester.pumpAndSettle();
          await tester.tap(find.text('close_shift'.tr).last);
          await tester.pumpAndSettle();
          expect(
            jsonRows(controller.closingInput?['counts']).single['note'],
            'Cash short by 0.50',
          );
          expect(
            jsonRows(controller.closingInput?['counts'])
                .single['declared_minor'],
            1600,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    }
  }
}
