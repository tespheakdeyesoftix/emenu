import 'dart:convert';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:emenu_pos/core/api_endpoint.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/core/register_shift_reports.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sale_list/widgets/sale_detail_dialog_widget.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/shifts/widgets/close_shift_dialog_widget.dart';
import 'package:emenu_pos/features/shifts/widgets/open_shift_dialog_widget.dart'
    show openWorkingDayWithConfirmation;
import 'package:emenu_pos/features/shifts/widgets/pending_shift_orders_dialog.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/shared/detail_dialog.dart';
import 'package:emenu_pos/shared/surface_card.dart';
import 'package:emenu_pos/ui/shift_view.dart';
import 'package:emenu_pos/ui/local_transaction_reset_dialog.dart';
import 'package:emenu_pos/ui/shift_reports_view.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:emenu_pos/auths/widgets/authorize_action_dialog.dart';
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
  String? operationPath;
  Json? closingInput;
  int registerReads = 0;

  @override
  Future<void> refreshRegister() async {
    registerReads++;
  }

  bool closeSucceeds = false;
  List<String> pendingIds = [];
  List<Json> dayOpenBills = [];
  List<Json> dayShifts = [];
  Json? dayBillDetail;
  (String, String, String?)? requestedDayBill;
  int drawerCommands = 0;
  late final _drawerSales = SaleService(
    this,
    openDrawer: (_) async {
      drawerCommands++;
      return true;
    },
  );
  @override
  SaleService get sales => _drawerSales;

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
    operationPath = path;
    closingInput = body;
    return closeSucceeds;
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
  Future<Json> readWorkingDayBill(
    String dayId,
    String billId, {
    String? profileId,
  }) async {
    requestedDayBill = (dayId, billId, profileId);
    return dayBillDetail ??
        await super.readWorkingDayBill(dayId, billId, profileId: profileId);
  }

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
      if (input['kind'] == 'day') ...{
        'open_bills': dayOpenBills,
        'shifts': dayShifts,
      },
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

void expectShiftPresentation(WidgetTester tester, Finder finder, Size size) {
  final page = ModalRoute.of(tester.element(finder));
  if (size.width < 600) {
    expect(page, isA<MaterialPageRoute<dynamic>>());
    expect(page!.fullscreenDialog, isTrue);
    final scaffold = find.descendant(
      of: finder,
      matching: find.byType(Scaffold),
    );
    expect(tester.getSize(scaffold), size);
  } else {
    expect(page, isA<DialogRoute<dynamic>>());
    expect(
      find.descendant(of: finder, matching: find.byType(Dialog)),
      findsOneWidget,
    );
  }
}

void main() {
  setUpAll(() async {
    timezones.initializeTimeZones();
    await (FontLoader(
      'Noto Sans Khmer',
    )..addFont(rootBundle.load('assets/fonts/NotoSansKhmer.ttf'))).load();
  });

  for (final locale in [const Locale('en'), const Locale('km')]) {
    testWidgets('compact shift fits large ${locale.languageCode} text', (
      tester,
    ) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      addTearDown(Get.reset);
      final register = _ShiftRegister(db, showClosingAmounts: true);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: locale,
          theme: AppTheme.light,
          supportedLocales: const [Locale('en'), Locale('km')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: ShiftView(register),
        ),
      );
      await tester.pumpAndSettle();

      for (final key in [
        'shift_current_short',
        'shift_pending_short',
        'shift_reports',
      ]) {
        final tab = find.widgetWithText(TextButton, key.tr).hitTestable();
        expect(tab, findsOneWidget);
        expect(tester.getSize(tab).height, greaterThanOrEqualTo(48));
      }
      expect(find.text('12/11/2026').hitTestable(), findsOneWidget);
      expect(find.text('close_shift'.tr).hitTestable(), findsOneWidget);
      expect(find.text('shift_summary'.tr).hitTestable(), findsOneWidget);
      expect(find.text('shift_current'.tr), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
    'pulling the current shift refreshes the register',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final register = _ShiftRegister(db, showClosingAmounts: true);
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(body: ShiftView(register)),
        ),
      );
      await tester.runAsync(() => db.customSelect('SELECT 1').get());
      await tester.pumpAndSettle();
      final list = find.byType(ListView);
      final initial = register.registerReads;
      await tester.dragFrom(
        tester.getTopLeft(list) + const Offset(36, 12),
        const Offset(0, 320),
      );
      await tester.pumpAndSettle();
      expect(register.registerReads, initial + 1);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('opening a working day asks for confirmation first', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(() async {
      Get.reset();
      await tester.runAsync(database.close);
    });
    final controller = _ShiftRegister(database, showClosingAmounts: true);
    final context = Map<String, dynamic>.from(
      controller.snapshot.value!['context'] as Map,
    )..remove('working_day');
    controller.snapshot.value = {
      ...controller.snapshot.value!,
      'context': context,
    };

    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () =>
                    openWorkingDayWithConfirmation(context, controller),
                child: Text('open_day'.tr),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final openDay = find.widgetWithText(FilledButton, 'open_day'.tr);
    await tester.tap(openDay);
    await tester.pumpAndSettle();
    expect(find.text('shift_confirm_open_day'.tr), findsOneWidget);
    expect(controller.operationPath, isNull);

    await tester.tap(find.widgetWithText(TextButton, 'cancel'.tr));
    await tester.pumpAndSettle();
    expect(controller.operationPath, isNull);

    await tester.tap(openDay);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'open_day'.tr),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.operationPath, ApiEndpoint.workingDays);
  });

  testWidgets(
    'local reset asks an unpaired owner to verify the business before clearing',
    (tester) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final register = _ShiftRegister(database, showClosingAmounts: true);
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showLocalTransactionReset(ctx, register),
                child: const Text('Review'),
              ),
            ),
          ),
        ),
      );
      Future<void> review() async {
        await tester.tap(find.text('Review'));
        await tester.pumpAndSettle();
      }

      await review();
      expect(find.byType(AlertDialog), findsNothing);
      register.operator.value = register.operator.value!.copyWith(
        role: 'owner',
      );
      register.paired.value = true;
      await review();
      expect(find.byType(AlertDialog), findsNothing);
      register.paired.value = false;
      await review();
      expect(find.text('Reset local transactions'), findsOneWidget);
      final confirm = find.widgetWithText(FilledButton, 'Back up and reset');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'fixture');
      await tester.pump();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    },
  );

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets(
      'pending bill acknowledgment stays in the review footer at $size',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          GetMaterialApp(
            locale: const Locale('km'),
            translations: PosTranslations(),
            supportedLocales: const [Locale('km')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: CloseShiftDialogWidget(
                subtitle: '',
                pendingBills: 2,
                review: true,
                rows: [
                  for (var i = 0; i < 18; i++)
                    {
                      ..._ShiftRegister.tender,
                      'payment_type_id': 'tender-$i',
                      'payment_type_name': 'Tender $i',
                      'expected_minor': 100,
                      'declared_minor': 100,
                      'variance_minor': 0,
                    },
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final acknowledgment = find.byType(CheckboxListTile);
        final close = find.widgetWithText(
          FilledButton,
          'shift_close_anyway'.tr,
        );
        final footerPosition = tester.getRect(acknowledgment);
        expect(acknowledgment.hitTestable(), findsOneWidget);
        expect(
          footerPosition.bottom,
          lessThanOrEqualTo(tester.getTopLeft(close).dy),
        );
        expect(tester.widget<FilledButton>(close).enabled, isFalse);
        final scroll = Scrollable.of(tester.element(find.text('Tender 0')))
            .position;
        expect(scroll.maxScrollExtent, greaterThan(0));
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(tester.getRect(acknowledgment), footerPosition);
        await tester.tap(acknowledgment);
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(close).enabled, isTrue);
      },
    );
  }

  for (final size in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets('cash in and cash out use responsive forms at $size', (
      tester,
    ) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      addTearDown(Get.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      final controller = _ShiftRegister(db, showClosingAmounts: true);
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(body: ShiftView(controller)),
        ),
      );
      await tester.runAsync(() => db.customSelect('SELECT 1').get());
      await tester.pumpAndSettle();
      for (final (kind, code) in [
        ('cash_in', 'add_change'),
        ('cash_out', 'safe_drop'),
      ]) {
        final open = find.widgetWithText(FilledButton, kind.tr);
        await tester.scrollUntilVisible(
          open.hitTestable(),
          200,
          scrollable: find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(open);
        await tester.pumpAndSettle();
        final form = find.byType(ResponsiveFormDialog);
        final mobile = size.width < 600;
        if (mobile) {
          expect(
            ModalRoute.of(tester.element(form)),
            isA<ModalBottomSheetRoute<dynamic>>(),
          );
          expect(tester.getRect(form).bottom, closeTo(size.height, 1));
        } else {
          expectShiftPresentation(tester, form, size);
        }
        expect(find.widgetWithText(TextButton, 'Back'), findsOneWidget);
        await tester.enterText(
          find.widgetWithText(TextField, 'Amount'),
          '2.50',
        );
        final save = find.widgetWithText(FilledButton, 'Save');
        if (mobile) {
          tester.view.viewInsets = const FakeViewPadding(bottom: 310);
          await tester.pumpAndSettle();
          expect(save.hitTestable(), findsOneWidget);
          expect(
            tester.getRect(save).bottom,
            lessThanOrEqualTo(size.height - 310),
          );
          tester.view.resetViewInsets();
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Reason'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('shift_reason_$code'.tr).last);
        await tester.pumpAndSettle();
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(form, findsNothing);
        expect(controller.closingInput, {
          'kind': kind,
          'payment_type_id': 'cash',
          'currency': 'USD',
          'amount_minor': 250,
          'reason': code,
          'reason_code': code,
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  testWidgets(
    'manual drawer requires authentication; cancel and wrong PIN do not open it',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      addTearDown(Get.reset);
      final controller = _ShiftRegister(db, showClosingAmounts: true);
      controller.stage.value = RegisterStage.ready;
      controller.pinConfigured.value = true;
      await tester.runAsync(() async {
        await db
            .into(db.registerInstallations)
            .insert(controller.installation.value!);
        await db.into(db.registerOperators).insert(controller.operator.value!);
        await controller.access.vault.write(
          key: 'emenu.pos.operator.staff',
          value: jsonEncode({'profile_id': 'profile'}),
        );
        await controller.access.configurePin('staff', '123456');
      });
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(body: ShiftView(controller)),
        ),
      );
      await tester.runAsync(() async {
        await db.customSelect('SELECT 1').get();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      Future<void> openDialog() async {
        await tester.ensureVisible(find.text('Open cash drawer'));
        await tester.tap(find.text('Open cash drawer'));
        await tester.pumpAndSettle();
        expect(find.byType(AuthorizeActionDialog), findsOneWidget);
      }

      await openDialog();
      expect(controller.drawerCommands, 0);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(controller.drawerCommands, 0);

      await openDialog();
      final pin = find.descendant(
        of: find.byType(AuthorizeActionDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(pin, '000000');
      await tester.pump();
      await tester.tap(find.text('Confirm'));
      // Advance both the widget clock and native SQLite/PBKDF2 work.
      for (
        var i = 0;
        i < 100 && find.text('INVALID_PIN'.tr).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byType(AuthorizeActionDialog), findsOneWidget);
      expect(find.text('INVALID_PIN'.tr), findsOneWidget);
      expect(controller.drawerCommands, 0);
      expect(
        (await tester.runAsync(() => db.operatorById('staff')))!.failedPins,
        1,
      );

      await tester.enterText(pin, '123456');
      await tester.pump();
      await tester.tap(find.text('Confirm'));
      for (var i = 0; i < 100 && controller.drawerCommands == 0; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.byType(AuthorizeActionDialog), findsNothing);
      expect(controller.drawerCommands, 1);
      expect(controller.operator.value!.id, 'staff');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  for (final visible in [true, false]) {
    testWidgets('zero closing counts with expected amounts visible=$visible', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      ShiftClosingInput? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showDialog<ShiftClosingInput>(
                  context: context,
                  builder: (_) => CloseShiftDialogWidget(
                    subtitle: '',
                    pendingBills: 0,
                    showClosingAmounts: visible,
                    rows: [
                      for (final (id, currency, expected) in [
                        ('FOC', 'USD', 0),
                        ('Cash Riel', 'KHR', 0),
                        ('Cash USD', 'USD', 500),
                      ])
                        {
                          'payment_type_id': id,
                          'payment_type_name': id,
                          'currency': currency,
                          'payment_kind': 'cash',
                          'expected_minor': expected,
                        },
                    ],
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final counts = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.keyboardType.index == TextInputType.number.index,
      );
      expect(
        tester
            .widgetList<TextField>(counts)
            .map((field) => field.controller!.text),
        [''],
      );
      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<TextField>(counts)
            .map((field) => field.controller!.text),
        visible ? ['0.00', '0', ''] : ['', '', ''],
      );
      if (visible) {
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();
        expect(find.text('INVALID_AMOUNT'.tr), findsOneWidget);
        await tester.tap(find.byIcon(Icons.visibility_off_outlined));
        await tester.pumpAndSettle();
        expect(find.text('FOC'), findsNothing);
        expect(find.text('Cash USD'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.visibility_outlined));
        await tester.pumpAndSettle();
        expect(find.text('FOC'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.copy_all_outlined));
        await tester.pump();
        expect(
          tester
              .widgetList<TextField>(counts)
              .map((field) => field.controller!.text),
          ['0.00', '0', '5.00'],
        );
        await tester.tap(find.byType(FilledButton));
        await tester.pumpAndSettle();
        expect(result!.counts.map((row) => row['declared_minor']), [0, 0, 500]);
      }
    });
  }

  test(
    'shift tax components reconcile after refunds and currency rounding',
    () async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      for (final (id, tax, fee) in [('bill', 120, 65), ('refund', -20, -5)]) {
        await db
            .into(db.localSales)
            .insert(
              LocalSale(
                id: id,
                profileId: 'profile',
                operatorId: 'operator',
                createdAt: DateTime(2026, 12, 1),
                currency: 'KHR',
                total: tax * 10,
                reversesSaleId: id == 'refund' ? 'bill' : null,
                request: jsonEncode({
                  'expected_context': {'shift_id': 'shift'},
                  'exchange_rate': '0.00025',
                  'tax_rule': {
                    'tax_1_name': 'VAT',
                    'tax_1_rate': 10,
                    'tax_2_name': 'Service',
                    'tax_2_rate': 5,
                  },
                  'bill_totals': {
                    'tax_minor': tax + fee,
                    'tax_1_amount': tax,
                    'tax_2_amount': fee,
                  },
                }),
              ),
            );
      }
      final report = await RegisterShiftReports(db)
          .readLocalSummary('profile', {'id': 'shift'}, []);
      final totals = ShiftTotals(report, {'currency': 'USD'});
      expect(totals.taxLines, {'VAT (10%)': 3, 'Service (5%)': 1});
      expect(totals.salesBreakdown, contains(('shift_sales_tax', 4)));
    },
  );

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

  test(
    'table and history navigation switch saved orders without rewriting them',
    () async {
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
      final second = pendingBill('second')
          .copyWith(tableId: const drift.Value('table-2'));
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
    },
  );

  for (final (locale, size) in [
    (const Locale('en'), const Size(1440, 850)),
    (const Locale('km'), const Size(390, 844)),
  ]) {
    testWidgets('working day review and report at ${size.width}px', (
      tester,
    ) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      final controller = _ShiftRegister(database, showClosingAmounts: true);
      controller.operator.value = controller.operator.value!.copyWith(
        role: 'owner',
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: locale,
          theme: AppTheme.light,
          supportedLocales: const [Locale('en'), Locale('km')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: ShiftView(controller)),
        ),
      );
      await tester.pumpAndSettle();
      final closeDay = find.widgetWithText(
        FilledButton,
        'close_working_day'.tr,
      );
      expect(closeDay, findsNothing);
      expect(find.text('12/11/2026'), findsOneWidget);
      final open = find.descendant(
        of: find.ancestor(
          of: find.text('working_day'.tr),
          matching: find.byType(SurfaceCard),
        ),
        matching: size.width < 600
            ? find.byTooltip('shift_day_report'.tr)
            : find.widgetWithText(TextButton, 'report'.tr),
      );
      await tester.ensureVisible(open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      final review = find.byType(ShiftDayReview);
      expectShiftPresentation(tester, review, size);
      expect(
        find.descendant(of: review, matching: find.text('12/11/2026')),
        findsOneWidget,
      );
      expect(find.text('shift_day_report'.tr), findsOneWidget);
      expect(find.text('shift_day_blocked'.tr), findsOneWidget);
      expect(find.text('shift_resolve_open_shift'.tr), findsOneWidget);
      final reports = find.descendant(
        of: review,
        matching: find.widgetWithText(OutlinedButton, 'shift_reports'.tr),
      );
      await tester.tap(reports);
      await tester.pumpAndSettle();
      final report = find.byType(ShiftReportDialog);
      expectShiftPresentation(tester, report, size);
      expect(tester.widget<ShiftReportDialog>(report).day, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(review, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(review, findsNothing);

      controller.dayOpenBills = [
        {
          'id': 'open-bill',
          'profile_id': 'profile',
          'profile_name': 'Front register',
          'table_label': 'U07',
          'customer_name': 'Walk-in',
          'currency': 'USD',
          'total_minor': 600,
        },
      ];
      controller.dayBillDetail = {
        ...controller.dayOpenBills.single,
        'updated_at': '2026-11-12T18:30:00Z',
        'status': 'submitted',
        'lines': [
          {
            'product_id': 'tea',
            'product_name': 'Iced tea',
            'quantity': 1,
            'unit_price_minor': 600,
            'total_minor': 600,
          },
        ],
      };
      controller.dayShifts = [
        {
          'id': 'shift',
          'profile_name': 'Front register',
          'closed_at': '2026-11-12T19:00:00Z',
        },
      ];
      final snapshot = controller.snapshot.value!;
      controller.snapshot.value = {
        ...snapshot,
        'context': {...jsonObject(snapshot['context']), 'cashier_shift': null},
      };
      await tester.pumpAndSettle();
      expect(open, findsOneWidget);
      final closeButton = tester.widget<FilledButton>(closeDay);
      expect(
        closeButton.style!.backgroundColor!.resolve({}),
        AppTheme.light.colorScheme.error,
      );
      expect(
        closeButton.style!.foregroundColor!.resolve({}),
        AppTheme.light.colorScheme.onError,
      );
      if (size.width >= 1200) {
        expect(
          tester.getCenter(open).dy,
          closeTo(tester.getCenter(closeDay).dy, .1),
        );
      }
      expect(find.text('open_shift'.tr), findsOneWidget);
      await tester.ensureVisible(closeDay);
      await tester.tap(closeDay);
      await tester.pumpAndSettle();
      expectShiftPresentation(tester, review, size);
      final confirm = find.descendant(
        of: review,
        matching: find.widgetWithText(FilledButton, 'close_day'.tr),
      );
      expect(find.text("${'shift_day_open_bills'.tr} (1)"), findsOneWidget);
      expect(find.text("${'table'.tr} U07"), findsOneWidget);
      expect(find.text(r'$6.00'), findsOneWidget);
      expect(find.text('shift_resolve_open_bill'.tr), findsOneWidget);
      expect(find.text('shift_resolve_open_shift'.tr), findsNothing);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(controller.operationPath, isNull);

      final billRow = find.widgetWithText(ListTile, "${'table'.tr} U07");
      await tester.ensureVisible(billRow);
      await tester.tap(billRow);
      await tester.pumpAndSettle();
      final billDetail = find.byType(SaleDetailDialogWidget);
      expectShiftPresentation(tester, billDetail, size);
      expect(
        tester.widget<SaleDetailDialogWidget>(billDetail).readOnly,
        isTrue,
      );
      expect(controller.requestedDayBill, ('day', 'open-bill', 'profile'));
      expect(find.text('Iced tea'), findsOneWidget);
      expect(find.text('sales_resume'.tr), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(review, findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

      final registerReads = controller.registerReads;
      controller.dayOpenBills = [];
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'shift_day_check_again'.tr),
      );
      await tester.pumpAndSettle();
      expect(controller.registerReads, registerReads + 1);
      expect(find.text('shift_day_ready'.tr), findsOneWidget);
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      final closePrompt = find.widgetWithText(
        AlertDialog,
        'shift_confirm_close_day'.tr,
      );
      final closeConfirmed = find.descendant(
        of: closePrompt,
        matching: find.widgetWithText(FilledButton, 'close_working_day'.tr),
      );
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(closePrompt, findsOneWidget);
      expect(controller.operationPath, isNull);
      await tester.tap(
        find.descendant(
          of: closePrompt,
          matching: find.widgetWithText(TextButton, 'cancel'.tr),
        ),
      );
      await tester.pumpAndSettle();
      expect(review, findsOneWidget);
      expect(controller.operationPath, isNull);

      await tester.tap(confirm);
      await tester.pumpAndSettle();
      await tester.tap(closeConfirmed);
      await tester.pumpAndSettle();
      expect(review, findsNothing);
      expect(controller.operationPath, ApiEndpoint.closeWorkingDayFor('day'));

      controller.operationPath = null;
      await tester.tap(closeDay);
      await tester.pumpAndSettle();
      expect(closePrompt, findsOneWidget);
      expect(controller.operationPath, isNull);
      await tester.tap(closeConfirmed);
      await tester.pumpAndSettle();
      expect(controller.operationPath, ApiEndpoint.closeWorkingDayFor('day'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });

    for (final showClosingAmounts in [true, false]) {
      testWidgets(
        'shift closing amounts=$showClosingAmounts in ${locale.languageCode} at ${size.width}px',
        (tester) async {
          final database = RegisterDatabase(NativeDatabase.memory());
          addTearDown(database.close);
          final controller = _ShiftRegister(
            database,
            showClosingAmounts: showClosingAmounts,
          )..closeSucceeds = true;
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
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
          final closeShift = find.byType(CloseShiftDialogWidget);
          expectShiftPresentation(tester, closeShift, size);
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
          expectShiftPresentation(tester, closeShift, size);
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
          expectShiftPresentation(tester, find.byType(ShiftReportDialog), size);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        },
      );
    }
  }
}
