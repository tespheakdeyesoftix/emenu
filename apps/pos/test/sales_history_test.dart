import 'dart:async';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_history_scope.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_history_entry.dart';
import 'package:emenu_pos/features/sale_list/history_browser.dart';
import 'package:emenu_pos/features/sale_list/sale_list_screen.dart';
import 'package:emenu_pos/features/sale_list/sale_list_binding.dart';
import 'package:emenu_pos/features/sale_list/sale_list_controller.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/shared/detail_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

final firstShift = DateTime.utc(2026, 11, 18, 1);
final secondShift = DateTime.utc(2026, 11, 18, 2);
final secondScope = RegisterHistoryScope(
  'register',
  RegisterHistoryPeriod.shift,
  'second',
  secondShift,
);

Json heldPayload(String status) => {
  'table_label': 'A-4',
  'table_status': status,
  'total_minor': 500,
  'currency': 'USD',
  'lines': [],
};

Json operating(String shift) => {
  'shift_id': shift,
  'working_day_id': null,
  'business_date': '2026-11-18',
};

Json hostedSale(String id, {int total = 500, String currency = 'USD'}) => {
  'id': id,
  'status': 'paid',
  'currency': currency,
  'total_minor': total,
  'item_quantity': 1,
  'shift_id': 'second',
  'created_at': secondShift.toIso8601String(),
  'customer_name': 'Pheakdey',
};

class HistoryRegister extends RegisterController {
  HistoryRegister(super.database, {this.serverRows});

  final List<Json>? serverRows;
  bool serverUnavailable = false;
  Completer<Json>? pendingServer;
  Completer<Json>? pendingDetail;
  int reads = 0;
  final archiveReads = <HistorySelection>[];

  @override
  Future<Json> readFilteredSalesHistory(
    String operatorId,
    HistorySelection? selection, {
    int? serverPage,
    List<String>? ids,
  }) async {
    if (context['cashier_shift'] != null || selection == null) {
      return readSalesHistory(operatorId, serverPage: serverPage);
    }
    archiveReads.add(selection);
    return {
      'history_scope': const RegisterHistoryScope.archive('register').toJson(),
      'history_filters': historyParameters(selection),
      if (serverPage == null)
        ...const RegisterHistory().toJson()
      else
        'sales': [hostedSale('possale_aaaaaaaa')],
    };
  }

  @override
  Future<Json> readSalesHistory(
    String operatorId, {
    int? serverPage,
    String? saleId,
  }) async {
    reads++;
    if (saleId != null && pendingDetail != null) return pendingDetail!.future;
    if (serverPage != null && pendingServer != null) {
      return pendingServer!.future;
    }
    final rows = [
      hostedSale('possale_aaaaaaaa'),
      {...hostedSale('possale_bbbbbbbb'), 'status': 'submitted'},
    ];
    if (saleId != null) {
      return {
        ...rows.singleWhere((row) => row['id'] == saleId),
        'business_id': 'business',
        'profile_id': 'register',
        'lines': [
          for (final session in ['first submission', 'second submission'])
            {
              'order_session': session,
              'ordered_at': secondShift.toIso8601String(),
              'ordered_by_name': session,
              'quantity': 1.25,
              'product_name': 'Coffee',
              'unit_price_minor': 200,
              'total_minor': 250,
            },
        ],
        'voided_lines': [
          {
            'quantity': 1.25,
            'product_name': 'Coffee',
            'unit_price_minor': 200,
            'total_minor': 250,
            'void_reason': 'Ordered by mistake',
          },
        ],
      };
    }
    if (serverPage != null && serverUnavailable) {
      throw const PosApiError(503, 'OFFLINE', 'Server unavailable');
    }
    return {
      'history_scope': secondScope.toJson(),
      if (serverPage == null)
        ...const RegisterHistory().toJson()
      else
        'sales': serverRows ?? rows,
    };
  }
}

void main() {
  setUpAll(tz.initializeTimeZones);

  test(
    'scopes checkout, discard and reversal and totals merged local/server rows',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      Future<void> checkout(String id, String? shift, DateTime time) =>
          db.queueSale(
            id: id,
            profileId: 'register',
            operatorId: 'cashier',
            total: 500,
            currency: 'USD',
            createdAt: time,
            request: {
              'draft': {
                if (shift != null) 'expected_context': operating(shift),
              },
              'quote': [
                {'quantity': 2},
              ],
            },
          );
      await checkout('prior', 'first', firstShift);
      for (var i = 0; i < 103; i++) {
        await checkout('current-$i', i == 0 ? null : 'second', secondShift);
      }
      await db.saveServerDraft('current-0', {'id': 'possale_poscopy'});
      await db.saveSettlement('current-0', {
        'id': 'possale_poscopy',
        'shift_id': 'second',
      });
      await db.queueReversal(
        id: 'reversal',
        original: await db.sale('prior'),
        operatorId: 'cashier',
        createdAt: secondShift,
        request: {
          'draft': {'expected_context': operating('second')},
        },
      );

      for (final (id, table, status) in [
        ('carryover', 'a', 'occupied'),
        ('discard', 'b', 'hold'),
        ('bill-please', 'c', 'bill_requested'),
        ('waiting', 'd', 'hold'),
      ]) {
        await db.holdBill(
          id: id,
          profileId: 'register',
          tableId: table,
          payload: {
            ...heldPayload(status),
            'operating_context': operating(
              id == 'carryover' ? 'first' : 'second',
            ),
          },
        );
      }
      await db.recordDiscardedBill(
        commandId: 'discard-command',
        bill: (await db.heldBill('register', 'discard'))!,
        operatorName: 'Cashier',
        time: secondShift,
        operating: operating('second'),
      );
      expect(await db.heldBill('register', 'discard'), isNull);
      final local = RegisterHistory.fromJson(
        (await db.salesHistory(secondScope)).toJson(),
      );
      expect(local.sales, hasLength(104));
      expect(local.discarded.single.billId, 'discard');
      final rows = buildSalesHistory(
        local,
        [
          hostedSale('possale_poscopy'),
          hostedSale('possale_other', total: 7000, currency: 'KHR'),
        ],
        secondScope,
        storeOperations: true,
        businessDate: (_) => '2026-11-18',
      );
      expect(rows.any((row) => row.id == 'prior'), isFalse);
      expect(rows.any((row) => row.id == 'possale_poscopy'), isFalse);
      expect(
        rows.singleWhere((row) => row.id == 'carryover').carryover,
        isTrue,
      );
      expect(salesHistoryTotals(rows, SaleHistoryStatus.all), {
        'USD': 51000,
        'KHR': 7000,
      });
      expect(salesHistoryTotals(rows, SaleHistoryStatus.voided), {'USD': 0});
      expect(salesHistoryTotals(rows, SaleHistoryStatus.submitted), {
        'USD': 500,
      });
      expect(salesHistoryTotals(rows, SaleHistoryStatus.billRequested), {
        'USD': 500,
      });
      expect(salesHistoryTotals(rows, SaleHistoryStatus.hold), {'USD': 500});

      final archive = await db.salesHistory(
        const RegisterHistoryScope.archive('register'),
        selection: (
          dates: (from: '2026-11-18', to: '2026-11-18'),
          shift: null,
          day: null,
        ),
      );
      expect(archive.sales.map((row) => row.$1.id), contains('prior'));
      expect(archive.discarded.single.billId, 'discard');
      expect(archive.held, isEmpty);
    },
  );

  Future<HistoryRegister> openHistory(
    WidgetTester tester,
    Size size, {
    List<Json>? serverRows,
  }) async {
    final register = HistoryRegister(
      RegisterDatabase(NativeDatabase.memory()),
      serverRows: serverRows,
    );
    addTearDown(() async {
      Get.reset();
      await register.database.close();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    register.paired.value = true;
    register.operator.value = const RegisterOperator(
      id: 'cashier',
      displayName: 'Cashier',
      email: 'cashier@example.test',
      role: 'cashier',
      failedPins: 0,
      accessRevoked: false,
    );
    register.snapshot.value = {
      'catalog': {'nodes': [], 'products': []},
      'context': {
        'profile': {
          'id': 'register',
          'config': {
            'cashier_shift_enabled': true,
            'table_status_colors': {'occupied': '#2A5483'},
          },
        },
        'cashier_shift': {
          'id': 'second',
          'opened_at': secondShift.toIso8601String(),
        },
        'business': {'currency': 'USD', 'timezone': 'Asia/Phnom_Penh'},
      },
    };
    SaleBinding(register).dependencies();
    SaleListBinding(register).dependencies();
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        theme: AppTheme.light,
        locale: const Locale('en'),
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: const Scaffold(body: SaleListScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return register;
  }

  testWidgets(
    'closed shift sales stay visible and a server receipt can be reprinted',
    (tester) async {
      final register = await openHistory(tester, const Size(1340, 900));
      register.installation.value = const RegisterInstallation(
        id: 1,
        apiOrigin: 'https://shop.example',
        businessId: 'business',
        businessSlug: 'shop',
        profileId: 'register',
        branchId: 'main',
      );
      (register.snapshot.value!['context'] as Map).remove('cashier_shift');
      register.snapshot.refresh();
      await tester.pumpAndSettle();

      expect(find.text('Sales from the last 7 days'), findsOneWidget);
      expect(
        register.archiveReads.first.dates?.to,
        register.operatingContext['business_date'],
      );
      expect(find.text('#AAAAAAAA').hitTestable(), findsOneWidget);
      expect(find.text('#BBBBBBBB'), findsNothing);
      await tester.tap(find.text('#AAAAAAAA'));
      await tester.pumpAndSettle();
      expect(find.text('Coffee'), findsOneWidget);
      expect(find.text('Reverse sale'), findsNothing);
      expect(find.text('Void Bill'), findsNothing);
      expect(find.text('Reopen Order'), findsNothing);
      await tester.tap(find.text('Reprint'));
      await tester.pumpAndSettle();
      expect(find.text('Print another copy of #AAAAAAAA?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      Get.find<SaleListController>().service.selectPeriod(
        (dates: null, shift: 'second', day: null),
      );
      await tester.pumpAndSettle();
      expect(register.archiveReads.last.shift, 'second');
      expect(find.text('Filtered sales history'), findsOneWidget);
      expect(find.text('#AAAAAAAA'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'pulling Sales reloads bills on a mobile register',
    (tester) async {
      final register = await openHistory(tester, const Size(390, 800));
      final before = register.reads;
      final grid = find.byType(GridView);
      await tester.dragFrom(
        tester.getTopLeft(grid) + const Offset(36, 12),
        const Offset(0, 320),
      );
      await tester.pumpAndSettle();
      expect(register.reads, greaterThan(before));
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  for (final size in [const Size(320, 720), const Size(390, 800), const Size(1340, 900)]) {
    testWidgets('Sales filters use the appropriate form at $size', (
      tester,
    ) async {
      await openHistory(tester, size);
      addTearDown(tester.view.resetViewInsets);
      final controller = Get.find<SaleListController>();
      controller.filters.value = const HistoryFilters(
        dates: (from: '2026-11-18', to: '2026-11-19'),
      );
      await tester.pumpAndSettle();
        final mobile = size.width < 600;
        await tester.tap(mobile
            ? find.widgetWithIcon(IconButton, Icons.tune)
            : find.widgetWithText(FilledButton, 'Filters'));
      await tester.pumpAndSettle();
      final form = find.byType(ResponsiveFormDialog);
      final route = ModalRoute.of(tester.element(form));
      if (mobile) {
        expect(route, isA<ModalBottomSheetRoute<dynamic>>());
        expect(tester.getRect(form).bottom, closeTo(size.height, 1));
      } else {
        expect(route, isA<DialogRoute<dynamic>>());
      }
      final range = find.descendant(
        of: form,
        matching: find.text('18/11/2026 – 19/11/2026'),
      );
      expect(range, findsOneWidget);
      await tester.tap(range);
      await tester.pumpAndSettle();
      final picker = find.byType(DateRangePickerDialog);
      final calendar = tester
          .widget<DateRangePickerDialog>(picker)
          .calendarDelegate;
      final localizations = MaterialLocalizations.of(tester.element(picker));
      expect(
        calendar.formatCompactDate(DateTime(2026, 11, 3), localizations),
        '03/11/2026',
      );
      expect(
        calendar.parseCompactDate('03/11/2026', localizations),
        DateTime(2026, 11, 3),
      );
      expect(calendar.parseCompactDate('31/11/2026', localizations), isNull);
      Navigator.of(tester.element(picker)).pop();
      await tester.pumpAndSettle();

      final customer = find.descendant(
        of: form,
        matching: find.widgetWithText(TextField, 'Customer'),
      );
      await tester.ensureVisible(customer);
      await tester.enterText(customer, 'Pheakdey');
      final apply = find.widgetWithText(FilledButton, 'Apply');
      if (mobile) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 310);
        await tester.pumpAndSettle();
        expect(apply.hitTestable(), findsOneWidget);
        expect(
          tester.getRect(apply).bottom,
          lessThanOrEqualTo(size.height - 310),
        );
        tester.view.resetViewInsets();
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(form, findsNothing);
      expect(
        controller.filters.value.fields[HistoryField.customer],
        'Pheakdey',
      );
      expect(find.text('18/11/2026 – 19/11/2026'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'compact Sales cards load remaining sales without a paging footer',
    (tester) async {
      await openHistory(
        tester,
        const Size(390, 800),
        serverRows: [
          for (var i = 1; i <= 25; i++)
            {
              ...hostedSale('sale-${i.toString().padLeft(2, '0')}'),
              'document_number': 'INV-$i',
              'table_label': 'Table 6',
              if (i == 1) 'reversed_by_sale_id': 'reversal',
            },
        ],
      );
      final controller = Get.find<SaleListController>();
      final grid = find.byType(GridView);
      final card = find.ancestor(
        of: find.text('INV-1'),
        matching: find.byType(Card),
      );
      int? displayedCount() =>
          tester.widget<GridView>(grid).childrenDelegate.estimatedChildCount;
      expect(tester.getSize(card).height, lessThan(140));
      expect(find.textContaining('18/11/2026'), findsWidgets);
      expect(find.text('Reversed'), findsOneWidget);
      expect(find.textContaining('Show more'), findsNothing);
      expect(displayedCount(), 20);

      controller.vertical.jumpTo(controller.vertical.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(displayedCount(), 25);

      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      controller.firstPage();
      await tester.pumpAndSettle();
      expect(find.text('Reversed'), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.view.physicalSize = const Size(1540, 1100);
      controller.cards.value = true;
      await tester.pumpAndSettle();
      expect(displayedCount(), 25);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'desktop table and cards open the same server detail; phone and Khmer fit',
    (tester) async {
      final register = await openHistory(tester, const Size(1340, 900));
      expect(find.text('Closed · 1'), findsOneWidget);
      expect(
        tester.widget<Icon>(find.descendant(
          of: find.ancestor(of: find.text('Submitted · 1'), matching: find.byType(Row)).first,
          matching: find.byIcon(Icons.circle),
        )).color,
        const Color(0xff2a5483),
      );
      expect(
        tester.widget<Text>(find.text('Submitted')).style?.color,
        const Color(0xff2a5483),
      );
      expect(find.text('Reference'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_done_outlined), findsNWidgets(2));

      await tester.tap(find.text('#AAAAAAAA'));
      await tester.pumpAndSettle();
      expect(find.text('Coffee'), findsOneWidget);
      expect(find.text('2.5'), findsOneWidget);
      expect(find.text('Coffee\nOrdered by mistake'), findsOneWidget);
      expect(find.textContaining('submission'), findsNothing);
      expect(find.text('Description'), findsOneWidget);
      expect(find.text('Summary'), findsOneWidget);
      expect(find.text('Reverse sale'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('history_view_options'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'sales_card_view'.tr));
      await tester.pumpAndSettle();
      expect(find.text('Reference'), findsNothing);
      expect(find.byIcon(Icons.cloud_done_outlined), findsNWidgets(2));
      expect(
        tester.widget<Text>(find.text('Submitted')).style?.color,
        const Color(0xff2a5483),
      );
      expect(
        tester.getTopLeft(find.text('#AAAAAAAA')).dy,
        tester.getTopLeft(find.text('#BBBBBBBB')).dy,
      );
      await tester.tap(find.text('#BBBBBBBB'));
      await tester.pumpAndSettle();
      expect(find.text('Sale details #BBBBBBBB'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      register.serverUnavailable = true;
      await tester.tap(find.byTooltip('history_view_options'.tr));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'refresh'.tr));
      await tester.pumpAndSettle();
      expect(find.textContaining('Totals may be incomplete'), findsOneWidget);
      expect(find.text('#AAAAAAAA'), findsOneWidget);

      tester.view.physicalSize = const Size(390, 780);
      final localeChange = Get.updateLocale(const Locale('km'));
      await tester.pumpAndSettle();
      await localeChange;
      expect(find.textContaining('វេនបច្ចុប្បន្ន'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('#AAAAAAAA')).dy,
        isNot(tester.getTopLeft(find.text('#BBBBBBBB')).dy),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('#AAAAAAAA'));
      await tester.pumpAndSettle();
      expect(find.text('Coffee'), findsWidgets);
      expect(find.byType(BackButton).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(BackButton).hitTestable());
      await tester.pumpAndSettle();

      // Responses from the previous operator must not populate the next scope.
      final controller = Get.find<SaleListController>();
      final service = controller.service;
      final generation = service.generation;
      final previousOperator = register.operator.value;
      final entry = service.rows.first;
      register.pendingServer = Completer<Json>();
      register.pendingDetail = Completer<Json>();
      service.refresh();
      final detail = service.loadDetail(entry, generation);
      final staleDetail = expectLater(detail, throwsStateError);
      controller.tab.value = SaleHistoryStatus.closed;
      register.operator.value = null;
      register.pendingServer!.complete({
        'history_scope': secondScope.toJson(),
        'sales': [hostedSale('stale')],
      });
      register.pendingDetail!.complete(hostedSale(entry.id));
      await staleDetail;
      await tester.pumpAndSettle();
      expect(service.rows, isEmpty);
      expect(service.isCurrent(generation), isFalse);
      expect(controller.tab.value, SaleHistoryStatus.all);

      register.pendingServer = null;
      register.pendingDetail = null;
      register.serverUnavailable = false;
      register.operator.value = previousOperator;
      await tester.pumpAndSettle();
      expect(service.rows, hasLength(2));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      final reads = register.reads;
      await tester.pump(const Duration(seconds: 35));
      expect(register.reads, reads, reason: 'Leaving the list stops polling');
    },
  );
}
