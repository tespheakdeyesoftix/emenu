import 'dart:convert';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_operating.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/employee_commission.dart';
import 'package:emenu_pos/features/sales/sale/sale_screen_settings.dart';
import 'package:emenu_pos/features/sales/sale/widgets/assign_employee_dialog.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_item_row.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_summary.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_cart.dart';
import 'package:emenu_pos/features/sales/sale_binding.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

const serviceProduct = <String, dynamic>{
  'id': 'massage',
  'name': 'Massage',
  'price_minor': 500,
  'require_select_employee': true,
};
const directory = <String, dynamic>{
  'currency': 'USD',
  'employees': [
    {
      'id': 'ann',
      'name': 'Ann',
      'code': 'A01',
      'attendance_status': 'present',
      'allow_pos_assignment': 1,
    },
    {
      'id': 'dan',
      'name': 'Dan',
      'code': 'D02',
      'attendance_status': 'present',
      'allow_pos_assignment': 1,
    },
  ],
  'standard_rates': [
    {'label': 'Standard massage', 'rate_minor': 100, 'duration_min': 60},
  ],
  'overtime_rates': [
    {'label': 'Overtime massage', 'rate_minor': 175, 'duration_min': 60},
  ],
};
const employeePhotoPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+apewAAAAASUVORK5CYII=';
const assignmentTotals = <String, Map<String, dynamic>>{
  'ann': {'served_minutes_today': 95, 'earned_today': {'USD': 1025, 'KHR': 4000}},
  'dan': {'served_minutes_today': 0, 'earned_today': {'USD': 0}},
};

void main() {
  setUpAll(tz.initializeTimeZones);
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  testWidgets('empty selected order offers an add products action', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final register = RegisterController(database)
      ..snapshot.value = {
        'context': {
          'profile': {
            'config': {'table_mode': 'disabled'},
          },
          'business': {'currency': 'USD'},
        },
        'catalog': {'products': const <Map<String, dynamic>>[]},
      };
    SaleBinding(register).dependencies();
    var tapped = false;
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 420,
              child: SaleCart(
                onAddProducts: () => tapped = true,
                sheetHeader: SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Choose a product to start an order.'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Add products'));
    await tester.pump();
    expect(tapped, isTrue);

    tester.view.physicalSize = const Size(1200, 844);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Add products'), findsNothing);

    tester.view.physicalSize = const Size(390, 844);
    register.add(
      const CartLine({'id': 'coffee', 'name': 'Coffee', 'price_minor': 500}),
    );
    await tester.pumpAndSettle();
    final filledAddButton = find.widgetWithText(FilledButton, 'Add products');
    expect(filledAddButton, findsOneWidget);
    final buttonRect = tester.getRect(filledAddButton);
    expect(buttonRect.width, greaterThan(390 * .8));
    expect(find.byType(CartSummary), findsOneWidget);
  });

  test(
    'matches portion labels before falling back to an equivalent duration',
    () {
      const rates = [
        {'label': '30 MN', 'duration_min': 30},
        {'label': '60MN', 'duration_min': 60},
        {'label': '1 H', 'duration_min': 60},
        {'label': '1H 30MN', 'duration_min': 90},
        {'label': '2H', 'duration_min': 120},
        {'label': 'Extended service', 'duration_min': 180},
      ];
      expect(matchingCommissionRateIndex({'label': ' 30mn '}, rates), 0);
      expect(matchingCommissionRateIndex({'label': '1H'}, rates), 2);
      expect(matchingCommissionRateIndex({'label': '60MN'}, rates), 1);
      expect(matchingCommissionRateIndex({'label': '90MN'}, rates), 3);
      expect(matchingCommissionRateIndex({'label': '1.5 hours'}, rates), 3);
      expect(
        matchingCommissionRateIndex({'label': '១ ម៉ោង ៣០ នាទី'}, rates),
        3,
      );
      expect(matchingCommissionRateIndex({'label': '180MN'}, rates), 5);
      expect(
        matchingCommissionRateIndex({
          'label': 'Massage',
          'label_en': '120 min',
        }, rates),
        4,
      );
      expect(
        matchingCommissionRateIndex({'label': '60 minutes'}, rates),
        isNull,
      );
      expect(
        matchingCommissionRateIndex({'label': '30–60 minutes'}, rates),
        isNull,
      );
      expect(matchingCommissionRateIndex({'label': '45MN'}, rates), isNull);
      expect(matchingCommissionRateIndex({'label': 'Unit'}, rates), isNull);
      expect(matchingCommissionRateIndex(null, rates), isNull);
      expect(
        matchingCommissionRateIndex({
          'label': '60MN',
          'duration_min': 90,
        }, rates),
        3,
      );
      expect(
        matchingCommissionRateIndex({
          'label': '60MN',
          'duration_min': 60,
        }, rates),
        isNull,
      );
      expect(
        matchingCommissionRateIndex(
          {'label': '2h'},
          [
            {'label': '120 min'},
          ],
        ),
        0,
      );
      expect(
        matchingCommissionRateIndex(
          {'label': '2h'},
          [
            {'label': '2h', 'duration_min': 30},
          ],
        ),
        isNull,
      );
    },
  );

  test(
    'a saved service duration takes precedence over the catalog portion',
    () {
      final line = CartLine.fromHeldSnapshot({
        'product': serviceProduct,
        'portion': {'label': 'Extended massage', 'duration_min': 120},
        'quantity': 1,
        'service_duration_min': 90,
      });

      expect(line.request['service_duration_min'], 90);
      expect(line.heldSnapshot['service_duration_min'], 90);
      expect(
        matchingCommissionRateIndex(line.portion, [
          {'duration_min': 90},
          {'duration_min': 120},
        ], serviceDurationMinutes: line.serviceDurationMinutes),
        0,
      );
    },
  );

  test('the chosen portion overrides the product duration when configured', () {
    const product = {...serviceProduct, 'service_duration_min': 45};
    const timedPortion = CartLine(product, portion: {'duration_min': 90});
    const otherPortion = CartLine(product, portion: {'label': 'Regular'});
    expect(timedPortion.request['service_duration_min'], 90);
    expect(otherPortion.heldSnapshot['service_duration_min'], 45);
  });

  testWidgets(
    'cart assigns multiple employees and keeps edits in the saved line',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final business = {
        'currency': 'USD',
        'secondary_exchange_rate': '4000',
        'timezone': 'Asia/Bangkok',
      };
      final register = RegisterController(database)
        ..snapshot.value = {
          'context': {
            'profile': {
              'config': {'table_mode': 'disabled'},
            },
            'business': business,
            'employee_assignment': {
              ...directory,
              'work_date': registerLocalDate({
                'business': business,
              }, DateTime.now()),
            },
          },
          'catalog': {
            'products': [serviceProduct],
          },
        };
      SaleBinding(register).dependencies();
      register.add(
        const CartLine(
          serviceProduct,
          portion: {'id': 'hour', 'label': '60MN', 'price_minor': 500},
        ),
      );
      register.operator.value = const RegisterOperator(
        id: 'owner',
        email: 'owner@example.test',
        displayName: 'Owner',
        role: 'owner',
        failedPins: 0,
        accessRevoked: false,
      );
      register.online.value = true;
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: const Scaffold(
            body: Center(child: SizedBox(width: 420, child: SaleCart())),
          ),
        ),
      );
      await tester.tap(find.text('Massage'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(OutlinedButton, 'Delete'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Assign employee'));
      await tester.pumpAndSettle();

      final dialog = find.byType(AssignEmployeeDialog);
      Finder inDialog(String text) =>
          find.descendant(of: dialog, matching: find.text(text));
      final service = find.byKey(const ValueKey('employee-assignment-service'));
      expect(inDialog('Massage'), findsOneWidget);
      expect(inDialog(r'60MN · 1 × $5.00'), findsOneWidget);
      expect(
        tester.getBottomLeft(service).dy,
        lessThan(tester.getTopLeft(inDialog('Ann')).dy),
      );
      await tester.enterText(find.byType(TextFormField), 'A01');
      await tester.pumpAndSettle();
      expect(inDialog('Dan'), findsNothing);
      await tester.tap(inDialog('Ann'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Add employee'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'D02');
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Dan'));
      await tester.tap(inDialog('OT rate'));
      await tester.pumpAndSettle();
      expect(inDialog('Standard massage'), findsNothing);
      await tester.tap(inDialog('Save'));
      await tester.pumpAndSettle();

      final saved = CartLine.fromHeldSnapshot(
        register.cart.single.heldSnapshot,
      );
      expect(saved.needsEmployee, isFalse);
      expect(saved.commissions!.map((row) => row.request), [
        {
          'employee_id': 'ann',
          'rate_type': 'standard_rate',
          'rate': 100,
          'duration_min': 60,
          'note': null,
        },
        {
          'employee_id': 'dan',
          'rate_type': 'ot_rate',
          'rate': 175,
          'duration_min': 60,
          'note': null,
        },
      ]);
      final ann = find.byKey(const ValueKey('cart-employee-ann'));
      expect(ann, findsOneWidget);
      expect(
        find.byTooltip('Ann\nStandard rate · \$1.00 · 60 min'),
        findsOneWidget,
      );
      expect(find.byTooltip('Dan\nOT rate · \$1.75 · 60 min'), findsOneWidget);
      final remove = find.descendant(
        of: ann,
        matching: find.byTooltip('Remove'),
      );
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(register.cart.single.commissions!.single.employeeId, 'dan');
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      expect(register.cart.single.needsEmployee, isTrue);
      final cartContext = tester.element(find.byType(SaleCart));
      final payment = Get.find<SaleController>().pay(
        cartContext,
        register.cartTotal,
      );
      await tester.pumpAndSettle();
      expect(
        inDialog(
          'Assign an employee to each required service before closing the bill.',
        ),
        findsOneWidget,
      );
      expect(inDialog('Massage'), findsOneWidget);
      await tester.tap(inDialog('Cancel'));
      await tester.pumpAndSettle();
      await payment;
      final controller = Get.find<SaleController>();
      final timedProduct = {...serviceProduct, 'service_duration_min': 45};
      final add = controller.addProduct(cartContext, timedProduct);
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(register.cart.last.request['service_duration_min'], 45);
      await tester.tap(inDialog('Cancel'));
      await tester.pumpAndSettle();
      await add;

      controller.service.screenSettings.value = const SaleScreenSettings(
        autoAssignEmployee: false,
      );
      await controller.addProduct(cartContext, timedProduct);
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(register.cart.last.quantity, 2);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('offline assignment cards use totals from locally paid bills', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 800);
    addTearDown(tester.view.reset);
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final now = DateTime.utc(2026, 12, 11, 3);
    const day = '2026-12-11';
    const profile = 'front_desk';
    const branch = 'main';
    final prepared = (await tester.runAsync(() async {
      await database.into(database.registerInstallations).insert(
        RegisterInstallationsCompanion.insert(
          apiOrigin: 'https://pos.example.test', businessSlug: 'spa',
          businessId: 'spa', branchId: branch, profileId: profile,
        ),
      );
      await database.saveSnapshot(profile, {
        'context': {
          'business': {
            'id': 'spa', 'currency': 'USD', 'timezone': 'Asia/Bangkok',
            'business_type': 'Spa & Massage', 'business_type_group': 'health_beauty',
          },
          'branch': {'id': branch},
          'profile': {'id': profile, 'branch_id': branch, 'config': {'table_mode': 'disabled'}},
          'employee_assignment': {...directory, 'branch_id': branch, 'work_date': day},
        },
        'catalog': {'products': [serviceProduct]},
      });
      await database.startStoreAuthority('spa_assignment', 'Asia/Bangkok');
      await database.into(database.localSales).insert(LocalSalesCompanion.insert(
        id: 'paid_service', profileId: profile, operatorId: 'owner',
        createdAt: now, total: 500, currency: 'USD', request: jsonEncode({
          'receipt': {'branch_id': branch, 'business_date': day},
          'quote': [{
            'service_duration_min': 75,
            'commissions': [
              {'employee_id': 'ann', 'rate_type': 'standard_rate', 'rate': 300},
              {'employee_id': 'ann', 'rate_type': 'ot_rate', 'rate': 125},
            ],
          }],
        }),
      ));
      return (
        snapshot: (await database.readSnapshot(profile))!,
        installation: (await database.installation())!,
      );
    }))!;
    final register = RegisterController(database, now: () => now)
      ..installation.value = prepared.installation
      ..operator.value = const RegisterOperator(
        id: 'owner', email: 'owner@example.test', displayName: 'Owner',
        role: 'owner', failedPins: 0, accessRevoked: false,
      )
      ..snapshot.value = prepared.snapshot;
    SaleBinding(register).dependencies();
    register.add(const CartLine(serviceProduct));
    final line = register.cart.single;
    late BuildContext saleContext;
    await tester.pumpWidget(GetMaterialApp(
      translations: PosTranslations(), locale: const Locale('en'),
      home: Builder(builder: (context) {
        saleContext = context;
        return const Scaffold();
      }),
    ));
    final assigning = Get.find<SaleController>().assignEmployee(saleContext, line);
    await tester.pumpAndSettle();
    expect(register.online.value, isFalse);
    expect(find.text('1h 15m'), findsOneWidget);
    expect(find.text(r'$4.25'), findsOneWidget);
    expect(find.text('0m'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Please select an employee.'), findsOneWidget);
    expect(register.cart.single, same(line));

    await tester.tap(find.text('Ann'));
    await tester.pumpAndSettle();
    expect(find.text('Please select an employee.'), findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('A valid commission rate is required.'), findsOneWidget);
    expect(register.cart.single, same(line));

    await tester.tap(find.text('Standard massage'));
    await tester.pumpAndSettle();
    expect(find.text('A valid commission rate is required.'), findsNothing);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await assigning;
    expect(find.byType(AssignEmployeeDialog), findsNothing);
    expect(register.cart.single.commissions!.single.employeeId, 'ann');
  });

  testWidgets('assignment dialog fits a phone and separates rate types', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: AssignEmployeeDialog(
          line: const CartLine(serviceProduct),
          directory: directory,
          currency: 'USD',
          exchangeRate: '4000',
          initial: <EmployeeCommission>[],
          requiredForPayment: true,
          loadDailyTotals: () async => assignmentTotals,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Earned'), findsNWidgets(2));
    expect(find.text('1h 35m'), findsOneWidget);
    expect(find.textContaining(r'$10.25'), findsOneWidget);
    expect(find.text('0m'), findsOneWidget);
    expect(find.text(r'$0.00'), findsOneWidget);
    expect(
      find.text(
        'Assign an employee to each required service before closing the bill.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Selected employees'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Please select an employee.'), findsOneWidget);
    expect(find.text('Ann'), findsOneWidget);
    await tester.tap(find.text('Ann'));
    await tester.pumpAndSettle();
    expect(find.text('Massage'), findsOneWidget);
    expect(find.text('Standard massage'), findsOneWidget);
    expect(find.text('Overtime massage'), findsNothing);
    await tester.tap(find.text('OT rate'));
    await tester.pumpAndSettle();
    expect(find.text('Overtime massage'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cart employee chips share one row and scroll at narrow widths', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(450, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final photo = Future.value(base64Decode(employeePhotoPng));
    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 420,
              child: CartItemRow(
                line: const CartLine(
                  serviceProduct,
                  commissions: [
                    EmployeeCommission(
                      employeeId: 'ann',
                      employeeName: 'Ann',
                      type: CommissionRateType.standard,
                      rate: 500,
                      durationMinutes: 60,
                    ),
                    EmployeeCommission(
                      employeeId: 'ann',
                      employeeName: 'Ann',
                      type: CommissionRateType.overtime,
                      rate: 725,
                      durationMinutes: 90,
                    ),
                    EmployeeCommission(
                      employeeId: 'dan',
                      employeeName: 'Dan',
                      type: CommissionRateType.standard,
                      rate: 500,
                    ),
                  ],
                ),
                statusColor: Colors.blue,
                amountAfterDiscount: 500,
                discountAmount: 0,
                currency: 'USD',
                selected: false,
                onSelect: () {},
                onQuantity: null,
                onEditQuantity: null,
                employeePhoto: (id) => id == 'ann' ? photo : null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final assignments = find.byKey(const ValueKey('cart-employee-assignments'));
    final ann = find.byKey(const ValueKey('cart-employee-ann'));
    final dan = find.byKey(const ValueKey('cart-employee-dan'));
    expect(ann, findsOneWidget);
    expect(
      find.descendant(of: ann, matching: find.byType(Image)),
      findsOneWidget,
    );
    expect(find.descendant(of: dan, matching: find.text('D')), findsOneWidget);
    expect(find.text(r'$5.00 · OT $7.25'), findsOneWidget);
    expect(
      find.byTooltip(
        'Ann\nStandard rate · \$5.00 · 60 min\nOT rate · \$7.25 · 90 min',
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dan, matching: find.text(r'$5.00')),
      findsOneWidget,
    );
    expect(tester.getCenter(ann).dy, closeTo(tester.getCenter(dan).dy, .1));
    expect(tester.getTopLeft(dan).dx, greaterThan(tester.getTopRight(ann).dx));
    final wideViewport = tester.getRect(assignments);
    expect(
      wideViewport.contains(tester.getCenter(dan)),
      isTrue,
      reason:
          'Employee chip ${tester.getRect(dan)} should fit in $wideViewport',
    );
    expect(find.byTooltip('Remove'), findsNothing);

    tester.view.physicalSize = const Size(210, 800);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(assignments);
    expect(tester.getRect(dan).right, greaterThan(viewport.right));
    for (var drag = 0; drag < 2; drag++) {
      await tester.dragFrom(
        viewport.centerRight - const Offset(8, 0),
        Offset(16 - viewport.width, 0),
      );
      await tester.pumpAndSettle();
    }
    expect(viewport.contains(tester.getCenter(dan)), isTrue);
    expect(tester.getCenter(ann).dy, closeTo(tester.getCenter(dan).dy, .1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'desktop assignment caps its size and keeps assigned employees disabled',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1215, 1113);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final photos = <String>[];
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: AssignEmployeeDialog(
            line: const CartLine(serviceProduct),
            exchangeRate: '4000',
            currency: 'USD',
            initial: const [],
            loadDailyTotals: () async => assignmentTotals,
            unavailableEmployeeIds: const {'busy'},
            directory: {
              ...directory,
              'standard_rates': [
                ...(directory['standard_rates'] as List),
                {'label': '30 MN', 'rate_minor': 75, 'duration_min': 30},
              ],
              'employees': [
                ...(directory['employees'] as List),
                {
                  'id': 'photo',
                  'name': 'Photo',
                  'attendance_status': 'present',
                  'allow_pos_assignment': 1,
                  'has_photo': true,
                },
                {
                  'id': 'busy',
                  'name': 'Busy',
                  'attendance_status': 'present',
                  'allow_pos_assignment': 1,
                },
                {
                  'id': 'absent',
                  'name': 'Absent',
                  'attendance_status': 'absent',
                  'allow_pos_assignment': 1,
                },
                {
                  'id': 'unmarked',
                  'name': 'Unmarked',
                  'attendance_status': 'unrecorded',
                  'allow_pos_assignment': 1,
                },
                {
                  'id': 'disabled',
                  'name': 'Disabled',
                  'attendance_status': 'present',
                  'allow_pos_assignment': 0,
                },
              ],
            },
            loadPhoto: (id) async {
              photos.add(id);
              return base64Decode(employeePhotoPng);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dialogSurface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      expect(tester.getSize(dialogSurface), const Size(1000, 700));
      final rateGrid = tester.widget<GridView>(find.byType(GridView));
      expect(
        (rateGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
            .crossAxisCount,
        2,
      );
      final rosterCard = find.ancestor(
        of: find.text('A01'),
        matching: find.byType(InkWell),
      );
      final danCard = find.ancestor(
        of: find.text('D02'),
        matching: find.byType(InkWell),
      );
      expect(tester.getTopLeft(rosterCard).dy, tester.getTopLeft(danCard).dy);
      expect(tester.getSize(rosterCard).height, lessThan(125));
      expect(photos, ['photo']);
      expect(find.byType(Image), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('Busy'), findsNothing);
      expect(find.text('Absent'), findsNothing);
      expect(find.text('Unmarked'), findsOneWidget);
      expect(find.text('Disabled'), findsNothing);
      expect(find.text('1h 35m'), findsOneWidget);
      expect(find.textContaining(r'$10.25'), findsOneWidget);
      await tester.tap(find.text('Ann'));
      await tester.tap(find.text('Standard massage'));
      await tester.pumpAndSettle();
      expect(find.text('Ann'), findsOneWidget);
      Material choice(String text) => tester.widget<Material>(
        find
            .ancestor(
              of: find.text(text).first,
              matching: find.byType(Material),
            )
            .first,
      );
      final colors = Theme.of(tester.element(find.text('Standard massage')))
          .colorScheme;
      expect(choice('Ann').color, colors.primary);
      expect(choice('Standard massage').color, colors.primary);
      await tester.tap(find.text('Add employee'));
      await tester.pumpAndSettle();
      expect(find.text('Ann'), findsNWidgets(2));
      expect(tester.widget<InkWell>(rosterCard).onTap, isNull);
      final selectedCard = find.ancestor(
        of: find.text('Ann'),
        matching: find.byType(Card),
      );
      final selectedList = find.ancestor(
        of: selectedCard,
        matching: find.byType(ListView),
      );
      expect(
        tester.getSize(selectedCard).width,
        tester.getSize(selectedList).width,
      );
      await tester.tap(find.text('OT rate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Overtime massage'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add employee'));
      await tester.pumpAndSettle();
      expect(find.text(r'Standard rate · $1.00'), findsOneWidget);
      expect(find.text(r'OT rate · $1.75'), findsOneWidget);
      expect(
        find.descendant(of: selectedCard, matching: find.byType(IconButton)),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      expect(selectedCard, findsNothing);
      expect(tester.widget<InkWell>(rosterCard).onTap, isNotNull);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Please select an employee.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
