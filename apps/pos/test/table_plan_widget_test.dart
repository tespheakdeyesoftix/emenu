import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/bookings/booking_controller.dart';
import 'package:emenu_pos/features/bookings/booking_service.dart';
import 'package:emenu_pos/features/bookings/widgets/booking_detail_widget.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_screen_settings_menu.dart';
import 'package:emenu_pos/features/sales/table/table_plan_view.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_bills_dialog.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_status_label.dart';
import 'package:emenu_pos/features/table_plan/table_plan_controller.dart';
import 'package:emenu_pos/features/table_plan/table_plan_models.dart';
import 'package:emenu_pos/features/table_plan/widgets/spatial_table_plan.dart';
import 'package:emenu_pos/features/table_plan/widgets/table_plan_canvas.dart';
import 'package:emenu_pos/features/table_plan/widgets/table_plan_editor.dart';
import 'package:emenu_pos/features/table_plan/widgets/table_plan_background.dart';
import 'package:emenu_pos/features/table_plan/widgets/table_plan_appearance_dialog.dart';
import 'package:emenu_pos/features/table_plan/widgets/table_plan_image_background.dart';
import 'package:image_picker/image_picker.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tz;

import 'support/table_plan_fixture.dart';

void main() {
  setUpAll(tz.initializeTimeZones);
  late RegisterDatabase db;
  late RegisterController register;
  late MemoryTablePlanApi api;
  late TablePlanController plan;
  setUp(() {
    db = RegisterDatabase(NativeDatabase.memory());
    register = RegisterController(db);
    register.operator.value = const RegisterOperator(
      id: 'owner', email: 'owner@example.test', displayName: 'Owner',
      role: 'owner', failedPins: 0, accessRevoked: false,
    );
    register.snapshot.value = {
      'context': {
        'business': {'currency': 'USD', 'timezone': 'Asia/Phnom_Penh'},
        'profile': {
          'id': 'profile',
          'name': 'Main',
          'config': {'table_mode': 'required'},
        },
        'capabilities': {'table_layout_config': true},
      },
      'tables': [planTable('t1'), planTable('t2')],
      'catalog': {'products': []},
      'customers': [],
    };
    register.tab.value = RegisterController.tablesTab;
    Get.put(SaleController(register.sales));
    api = MemoryTablePlanApi();
    plan = api.controller();
    Get.put<TablePlanController>(plan);
  });
  tearDown(() async {
    Get.reset();
    await db.close();
  });
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1200, 850),
    ThemeData? theme,
    GlobalKey? capture,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GetMaterialApp(
        theme: theme,
        locale: const Locale('en'),
        translations: PosTranslations(),
        builder: capture == null
            ? null
            : (_, content) => RepaintBoundary(key: capture, child: content),
        home: Scaffold(body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'pulling a short table grid refreshes its saved layout',
    (tester) async {
      await pump(tester, const TablePlanView(), size: const Size(390, 760));
      api.groupRows = [planGroup('fresh')];
      final grid = find.byType(GridView);
      await tester.dragFrom(
        tester.getTopLeft(grid) + const Offset(32, 12),
        const Offset(0, 320),
      );
      await tester.pumpAndSettle();
      expect(plan.groups.map((group) => group.id), ['fresh']);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  Future<void> openEditor(WidgetTester tester) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => TablePlanEditor.open(context, plan, register.sales),
          child: const Text('Edit'),
        ),
      ),
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'app bar menu exposes management only for capable large-screen tables',
    (tester) async {
      for (final (large, capable, expected) in [
        (true, true, true),
        (false, true, false),
        (true, false, false),
      ]) {
        register
                .snapshot
                .value!['context']['capabilities']['table_layout_config'] =
            capable;
        await pump(tester, SaleScreenSettingsMenu(tablePlanLargeScreen: large));
        await tester.tap(
          find.byKey(const ValueKey('sale-screen-settings-menu')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Table plan management'),
          expected ? findsOneWidget : findsNothing,
        );
        if (expected) {
          await tester.tap(find.text('Table plan management'));
          await tester.pumpAndSettle();
          expect(find.byType(TablePlanEditor), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        } else {
          await tester.tapAt(const Offset(700, 700));
          await tester.pumpAndSettle();
        }
      }
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'saved plan uses desktop canvas and mobile keeps the existing grid',
    (tester) async {
      await plan.refreshDisplay();
      for (final width in [1200.0, 900.0, 799.0, 390.0, 1200.0]) {
        await pump(tester, const TablePlanView(), size: Size(width, 850));
        final groupSelector = find.descendant(
          of: find.byType(GroupedTableCards),
          matching: find.byType(TabBar),
        );
        // Only the desktop layout includes the second, empty table group.
        expect(
          groupSelector,
          width >= tablePlanBreakpoint ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(SpatialTablePlan),
          width >= tablePlanBreakpoint ? findsOneWidget : findsNothing,
        );
        expect(find.text('T1'), findsOneWidget);
        expect(find.text('T2'), findsOneWidget);
        expect(find.byKey(const ValueKey('resize-t1')), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );
  testWidgets(
    'spatial placements and unplaced tray preserve table tap callbacks',
    (tester) async {
      final taps = <String>[];
      final tables = register.sales.tables;
      await pump(
        tester,
        GroupedTableCards(
          tables: tables,
          layoutGroups: [
            TablePlanGroup.fromJson(planGroup('main', layout: planLayout())),
          ],
          totals: register.sales.tableSaleTotals(tables),
          pendingBills: register.sales.pendingTableBills(tables),
          currency: 'USD',
          configuredColors: const {},
          tableStatus: register.sales.tableStatus,
          onTableTap: (_, table) => taps.add(table['id']),
        ),
      );
      await tester.tap(find.text('T1'));
      await tester.tap(find.text('T2'));
      expect(taps, ['t1', 't2']);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [390.0, 1200.0]) {
    testWidgets('booked table opens details and retains pending bills at $width', (
      tester,
    ) async {
      const id = 'BK-1234567890ABCDEF';
      const booking = {
        'id': id,
        'status': 'confirmed',
        'arrivalDate': '2026-12-04',
        'arrivalTime': '15:30',
        'guestName': 'Sam Sok',
        'pax': 3,
      };
      Get.put(
        BookingController(BookingService((path, _) async {
          expect(path, '/bookings/$id');
          return {'booking': {...booking, 'tableLabels': ['T1']}};
        })),
      );
      void showTable({required int bills, String status = 'confirmed'}) {
        register.snapshot.value = {
          ...register.snapshot.value!,
          'tables': [
            {
              ...planTable('t1'),
              'booking': {...booking, 'status': status},
              'status': bills == 0 ? 'booked' : 'occupied',
              'pending_sales': [
                for (var index = 0; index < bills; index++)
                  {
                    'id': 'bill-$index',
                    'status': 'submitted',
                    'customer_name': index == 0 ? 'Walk-in' : 'Second bill',
                  },
              ],
            },
            planTable('t2'),
          ],
        };
      }

      Future<void> tap(Finder target) async {
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await plan.refreshDisplay();
      showTable(bills: 0);
      await pump(tester, const TablePlanView(), size: Size(width, 850));
      final table = find.text('T1');
      final bookedColor = tableStatusColor('booked', const {});
      final booked = find.ancestor(
        of: table,
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.color == bookedColor,
        ),
      );
      expect(booked, findsOneWidget);
      await tap(table);
      final detail = find.byType(BookingDetailWidget);
      expect(detail, findsOneWidget);
      expect(find.textContaining('04/12/2026'), findsWidgets);
      await tap(find.descendant(of: detail, matching: find.byType(CloseButton)));

      showTable(bills: 1);
      await tester.pumpAndSettle();
      expect(booked, findsOneWidget);
      await tap(table);
      expect(find.byType(TableBillsDialog), findsOneWidget);
      final bookingCard = find.text('Sam Sok');
      final bill = find.text('Walk-in');
      expect(
        tester.getBottomLeft(bookingCard).dy,
        lessThan(tester.getTopLeft(bill).dy),
      );
      await tap(bookingCard);
      expect(detail, findsOneWidget);
      expect(find.byType(TableBillsDialog), findsNothing);
      await tap(find.descendant(of: detail, matching: find.byType(CloseButton)));

      showTable(bills: 0, status: 'requested');
      await tester.pumpAndSettle();
      expect(booked, findsNothing);

      showTable(bills: 2, status: 'checked_in');
      await tester.pumpAndSettle();
      expect(booked, findsNothing);
      final occupiedColor = tableStatusColor('occupied', const {});
      expect(
        find.ancestor(
          of: table,
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.color == occupiedColor,
          ),
        ),
        findsOneWidget,
      );
      await tap(table);
      expect(find.byType(TableBillsDialog), findsOneWidget);
      expect(bookingCard, findsNothing);
      expect(bill, findsOneWidget);
      expect(find.text('Second bill'), findsOneWidget);
    });
  }
  testWidgets(
    'dirty group switch can cancel, discard or save; offline disables editing',
    (tester) async {
      await openEditor(tester);
      plan.move('t1', const Offset(30, 0), 1);
      await tester.pumpAndSettle();
      Future<void> chooseEmpty() async {
        await tester.tap(find.byKey(const ValueKey('table-plan-group')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Empty group').last);
        await tester.pumpAndSettle();
      }

      await chooseEmpty();
      expect(
        find.text('Save your changes before leaving this group?'),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      expect(plan.selected.value!.id, 'main');
      expect(plan.dirty, isTrue);
      await chooseEmpty();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Discard'),
        ),
      );
      await tester.pumpAndSettle();
      expect(plan.selected.value!.id, 'empty');
      expect(api.writes, isEmpty);
      await plan.selectGroup('main');
      plan.move('t1', const Offset(40, 0), 1);
      await tester.pumpAndSettle();
      await chooseEmpty();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Save'),
        ),
      );
      await tester.pumpAndSettle();
      expect(api.writes, hasLength(1));
      expect(plan.selected.value!.id, 'empty');
      await plan.selectGroup('main');
      plan.online.value = false;
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('table-plan-save')))
            .onPressed,
        isNull,
      );
      expect(find.byKey(const ValueKey('resize-t1')), findsNothing);
      expect(
        find.text('Connect online to edit and save the table layout.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('reset is confirmed, staged, and only sent on Save', (
    tester,
  ) async {
    await openEditor(tester);
    await tester.tap(find.byKey(const ValueKey('table-plan-reset')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Cancel'),
      ),
    );
    await tester.pumpAndSettle();
    expect(plan.dirty, isFalse);
    await tester.tap(find.byKey(const ValueKey('table-plan-reset')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    expect(plan.resetRequested.value, isTrue);
    await tester.tap(find.byKey(const ValueKey('table-plan-save')));
    await tester.pumpAndSettle();
    expect(api.writes.single.body['table_layout_config'], isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
  testWidgets(
    'canvas pans to distant tables and keeps shape geometry after resizing',
    (tester) async {
      final layout = TableLayout(
        width: 3000,
        height: 2000,
        tables: [
          const TablePlacement(
            tableId: 'far',
            x: 2500,
            y: 1500,
            width: 220,
            height: 220,
            shape: TablePlanShape.circle,
          ),
        ],
      );
      Widget canvas() => TablePlanCanvas(
        layout: layout,
        tableBuilder: (p) => const Material(child: Text('Far table')),
      );
      await pump(tester, canvas(), size: const Size(900, 600));
      final horizontal = tester
          .widget<SingleChildScrollView>(
            find.byKey(const ValueKey('table-plan-horizontal')),
          )
          .controller!;
      final vertical = tester
          .widget<SingleChildScrollView>(
            find.byKey(const ValueKey('table-plan-vertical')),
          )
          .controller!;
      expect(horizontal.position.maxScrollExtent, greaterThan(0));
      expect(vertical.position.maxScrollExtent, greaterThan(0));
      horizontal.jumpTo(horizontal.position.maxScrollExtent);
      vertical.jumpTo(vertical.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(find.text('Far table').hitTestable(), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(1200, 800));
      await tester.pumpAndSettle();
      expect(layout.tables.single.width, layout.tables.single.height);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('editor fills the width after window resizing and fit reset', (
    tester,
  ) async {
    await openEditor(tester);
    final original = plan.draft.value!.toJson();
    for (final width in [900.0, 1800.0]) {
      await tester.binding.setSurfaceSize(Size(width, 850));
      await tester.pumpAndSettle();
      final viewport = tester.getSize(
        find.byKey(const ValueKey('table-plan-horizontal')),
      );
      final scale = tester
          .widget<DraggablePlanTable>(find.byType(DraggablePlanTable).first)
          .scale;
      expect(plan.draft.value!.width * scale, closeTo(viewport.width, .01));
      final scroll = tester
          .widget<SingleChildScrollView>(
            find.byKey(const ValueKey('table-plan-horizontal')),
          )
          .controller!;
      expect(scroll.position.maxScrollExtent, closeTo(0, .01));
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      await tester.tap(find.byTooltip('Fit to width'));
      await tester.pumpAndSettle();
      expect(scroll.position.maxScrollExtent, closeTo(0, .01));
      expect(plan.draft.value!.toJson(), original);
    }
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  for (final kind in [ui.PointerDeviceKind.touch, ui.PointerDeviceKind.mouse]) {
    testWidgets(
      '${kind.name} drag and resize use the current scale without HTTP writes',
      (tester) async {
        await openEditor(tester);
        await tester.tap(find.byTooltip('Zoom in'));
        await tester.pumpAndSettle();
        final drag = find.byKey(const ValueKey('drag-t1'));
        final scale = tester
            .widget<DraggablePlanTable>(find.byType(DraggablePlanTable))
            .scale;
        final gesture = await tester.startGesture(
          tester.getCenter(drag),
          kind: kind,
        );
        await gesture.moveBy(const Offset(25, 0));
        await tester.pump();
        final before = plan.draft.value!.tables.single;
        await gesture.moveBy(const Offset(48, 24));
        await tester.pump();
        await gesture.up();
        final moved = plan.draft.value!.tables.single;
        expect(moved.x, closeTo(before.x + 48 / scale, .01));
        expect(moved.y, closeTo(before.y + 24 / scale, .01));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButton<TablePlanShape>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Circle').last);
        await tester.pumpAndSettle();
        final resizeScale = tester
            .widget<DraggablePlanTable>(find.byType(DraggablePlanTable))
            .scale;
        final handle = find.byKey(const ValueKey('resize-t1'));
        final resizing = await tester.startGesture(
          tester.getCenter(handle),
          kind: kind,
        );
        await resizing.moveBy(const Offset(25, 0));
        await tester.pump();
        final size = plan.draft.value!.tables.single.width;
        await resizing.moveBy(const Offset(36, 18));
        await tester.pump();
        await resizing.up();
        expect(
          plan.draft.value!.tables.single.width,
          closeTo(size + 36 / resizeScale, .01),
        );
        expect(
          plan.draft.value!.tables.single.height,
          plan.draft.value!.tables.single.width,
        );
        expect(plan.dirty, isTrue);
        expect(api.writes, isEmpty);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('bulk size dialog validates, previews small tables and saves', (
    tester,
  ) async {
    await openEditor(tester);
    await tester.tap(find.byKey(const ValueKey('table-plan-resize-all')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('table_plan_table_width')),
      '0',
    );
    await tester.tap(find.text('Apply to all tables'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(plan.dirty, isFalse);
    await tester.enterText(
      find.byKey(const ValueKey('table_plan_table_width')),
      '80',
    );
    await tester.enterText(
      find.byKey(const ValueKey('table_plan_table_height')),
      '60',
    );
    await tester.tap(find.text('Apply to all tables'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(plan.draft.value!.tables.single.width, 80);
    expect(plan.draft.value!.tables.single.height, 60);
    expect(api.writes, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('table-plan-save')));
    await tester.pumpAndSettle();
    expect(
      api.writes.single.body['table_layout_config']['tables'][0]['width'],
      80,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('appearance presets preview and selected color survives Save', (
    tester,
  ) async {
    await openEditor(tester);
    await tester.tap(find.byKey(const ValueKey('drag-t1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('table-plan-appearance')));
    await tester.pumpAndSettle();
    for (final preset in TablePlanBackground.values) {
      await tester.tap(find.byKey(ValueKey('background-${preset.name}')));
      await tester.pumpAndSettle();
      expect(plan.draft.value!.background, preset);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(find.byKey(const ValueKey('background-wood')));
    final input = find.byKey(const ValueKey('table-plan-color-hex'));
    await tester.ensureVisible(input);
    await tester.enterText(input, '#bad');
    final apply = find.byKey(const ValueKey('table-plan-color-selected'));
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(input, '#D9B99B');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(plan.draft.value!.tables.single.backgroundColor, '#D9B99B');
    expect(api.writes, isEmpty);
    final background =
        tester
                .widget<CustomPaint>(
                  find.byKey(const ValueKey('table-plan-background')),
                )
                .painter
            as TablePlanBackgroundPainter;
    expect(background.background, TablePlanBackground.wood);
    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(PlanTableCard),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, const Color(0xffd9b99b));
    await tester.tap(find.byKey(const ValueKey('table-plan-save')));
    await tester.pumpAndSettle();
    expect(plan.selected.value!.layout!.background, TablePlanBackground.wood);
    expect(
      plan.selected.value!.layout!.tables.single.backgroundColor,
      '#D9B99B',
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'upload dialog validates files, previews image and allows removal',
    (tester) async {
      for (final (family, asset) in [
        ('Noto Sans Khmer', 'assets/fonts/NotoSansKhmer.ttf'),
        ('Battambang', 'assets/fonts/Battambang-Regular.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
      }
      await plan.begin('main');
      final capture = GlobalKey();
      final bytes = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawColor(const Color(0xfff5f1e8), BlendMode.src);
        final walls = Paint()
          ..color = const Color(0xff555555)
          ..strokeWidth = 8
          ..style = PaintingStyle.stroke;
        canvas.drawRect(const Rect.fromLTWH(10, 10, 580, 380), walls);
        canvas.drawLine(const Offset(300, 10), const Offset(300, 250), walls);
        final picture = recorder.endRecording();
        final image = await picture.toImage(600, 400);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        picture.dispose();
        return data!.buffer.asUint8List();
      });
      var invalid = true;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => TablePlanAppearanceDialog(
                controller: plan,
                pickImage: () async => XFile.fromData(
                  invalid ? bytes!.sublist(0, 3) : bytes!,
                  name: 'floor-plan.png',
                  mimeType: 'image/png',
                ),
              ),
            ),
            child: const Text('Appearance'),
          ),
        ),
        size: const Size(1280, 960),
        theme: AppTheme.light,
        capture: capture,
      );
      await tester.tap(find.text('Appearance'));
      await tester.pumpAndSettle();
      expect(find.textContaining('8 MB'), findsOneWidget);
      Future<void> upload() async {
        final button = tester.widget<OutlinedButton>(
          find.byKey(const ValueKey('table-plan-upload-image')),
        );
        await tester.runAsync(() async {
          await (button.onPressed! as dynamic)();
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 20));
        });
        await tester.pumpAndSettle();
      }

      await upload();
      expect(plan.draft.value!.image, isNull);
      expect(find.text('table_plan_image_type_error'.tr), findsOneWidget);
      invalid = false;
      await upload();
      expect(plan.draft.value!.image!.width, 600);
      expect(api.writes, isEmpty);
      expect(find.byType(TablePlanImageBackground), findsOneWidget);
      final preview = find.descendant(
        of: find.byType(TablePlanImageBackground),
        matching: find.byType(Image),
      );
      await tester.runAsync(
        () => precacheImage(
          tester.widget<Image>(preview).image,
          tester.element(preview),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Image>(
              find.descendant(
                of: find.byType(TablePlanImageBackground),
                matching: find.byType(Image),
              ),
            )
            .fit,
        BoxFit.contain,
      );
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image =
            await (capture.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/table-plan-preview').create(recursive: true);
        await File('build/table-plan-preview/upload-dialog.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      final remove = find.byKey(const ValueKey('table-plan-remove-image'));
      await tester.ensureVisible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(plan.draft.value!.image, isNull);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('overlapping placements stay reachable through All tables', (
    tester,
  ) async {
    final tables = register.sales.tables;
    final layout = planLayout().copyWith(
      tables: [
        planLayout().tables.single,
        const TablePlacement(
          tableId: 't2',
          x: 40,
          y: 60,
          width: 200,
          height: 160,
        ),
      ],
    );
    final taps = <String>[];
    plan.groups.assignAll([
      TablePlanGroup.fromJson(planGroup('main', layout: layout)),
    ]);
    await pump(
      tester,
      Scaffold(
        appBar: AppBar(actions: const [TablePlanViewToggle()]),
        body: Obx(
          () => GroupedTableCards(
            showAllTables: Get.find<SaleController>().tablePlanGrid.value,
            tables: tables,
            layoutGroups: [
              TablePlanGroup.fromJson(planGroup('main', layout: layout)),
            ],
            totals: register.sales.tableSaleTotals(tables),
            pendingBills: register.sales.pendingTableBills(tables),
            currency: 'USD',
            configuredColors: const {},
            tableStatus: register.sales.tableStatus,
            onTableTap: (_, table) => taps.add(table['id']),
          ),
        ),
      ),
    );
    final toggle = find.byKey(const ValueKey('table-plan-toggle-list'));
    expect(
      find.descendant(of: find.byType(AppBar), matching: toggle),
      findsOneWidget,
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('T1'));
    await tester.tap(find.text('T2'));
    expect(taps, ['t1', 't2']);
    await tester.tap(find.byTooltip('Table plan'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('saved-table-plan')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'actual register app bar opens the editor and hides it below content breakpoint',
    (tester) async {
      await pump(tester, RegisterShell(register), size: const Size(1280, 850));
      await tester.tap(find.byKey(const ValueKey('sale-screen-settings-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Table plan management'));
      await tester.pumpAndSettle();
      expect(find.byType(TablePlanEditor), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.binding.setSurfaceSize(const Size(790, 850));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sale-screen-settings-menu')));
      await tester.pumpAndSettle();
      expect(find.text('Table plan management'), findsNothing);
      await tester.tapAt(const Offset(500, 700));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('Khmer editor renders all shapes and produces a visual preview', (
    tester,
  ) async {
    for (final (family, asset) in [
      ('Noto Sans Khmer', 'assets/fonts/NotoSansKhmer.ttf'),
      ('Battambang', 'assets/fonts/Battambang-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
    api.tableRows = [for (var i = 0; i < 4; i++) planTable('t${i + 1}')];
    final layout = TableLayout(
      width: 1200,
      height: 800,
      tables: [
        for (var i = 0; i < 4; i++)
          TablePlacement(
            tableId: 't${i + 1}',
            x: 40 + i * 280,
            y: 80,
            width: 240,
            height: i == 2 ? 240 : 180,
            shape: TablePlanShape.values[i],
          ),
      ],
    );
    api.groupRows[0] = planGroup('main', layout: layout);
    final capture = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        locale: const Locale('km'),
        translations: PosTranslations(),
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (_, child) => RepaintBoundary(key: capture, child: child),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  TablePlanEditor.open(context, plan, register.sales),
              child: const Text('Edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final image =
          await (capture.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/table-plan-preview').create(recursive: true);
      await File('build/table-plan-preview/editor-km.png')
          .writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });
    await tester.tap(find.byKey(const ValueKey('table-plan-appearance')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('background-wood')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final image =
          await (capture.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/table-plan-preview/appearance-km.png')
          .writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });
    await tester.tap(find.text('close'.tr));
    await tester.pumpAndSettle();
    plan.discard();
    await tester.tap(find.text('cancel'.tr));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'spatial cards retain live bill status, counts, guests, totals and elapsed time',
    (tester) async {
      final opened = DateTime.now().subtract(const Duration(minutes: 12));
      register.snapshot.value!['tables'][0]['pending_sales'] = [
        {
          'id': 'one',
          'status': 'submitted',
          'guest_cover': 2,
          'total_minor': 1000,
          'created_at': opened.toIso8601String(),
        },
        {
          'id': 'two',
          'status': 'bill_requested',
          'guest_cover': 3,
          'total_minor': 500,
          'created_at': opened
              .add(const Duration(minutes: 2))
              .toIso8601String(),
        },
      ];
      final tables = register.sales.tables;
      await pump(
        tester,
        Obx(
          () => GroupedTableCards(
            tables: tables,
            layoutGroups: [
              TablePlanGroup.fromJson(planGroup('main', layout: planLayout())),
            ],
            totals: register.sales.tableSaleTotals(tables),
            pendingBills: register.sales.pendingTableBills(tables),
            currency: 'USD',
            configuredColors: const {},
            tableStatus: register.sales.tableStatus,
          ),
        ),
      );
      var card = tester.widget<PlanTableCard>(find.byType(PlanTableCard));
      expect(card.status, 'bill_requested');
      expect(card.totals, (
        guests: 5,
        amount: 1500,
        pendingBills: 2,
        openedAt: opened,
      ));
      expect(find.text(r'$15.00'), findsOneWidget);
      expect(find.byTooltip('table_time_open'.tr), findsOneWidget);
      register.heldBills.add(
        HeldBill(
          id: 'three',
          profileId: 'profile',
          tableId: 't1',
          payload: '{"status":"hold"}',
          revision: 1,
          updatedAt: DateTime.now(),
        ),
      );
      await tester.pumpAndSettle();
      card = tester.widget<PlanTableCard>(find.byType(PlanTableCard));
      expect(card.status, 'hold');
      expect(card.totals.pendingBills, 3);
      expect(card.totals.amount, 1500);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('saved plan fills width and small shapes keep readable labels', (
    tester,
  ) async {
    for (final (family, asset) in [
      ('Noto Sans Khmer', 'assets/fonts/NotoSansKhmer.ttf'),
      ('Battambang', 'assets/fonts/Battambang-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
    }
    final capture = GlobalKey();
    final placements = [
      const TablePlacement(
        tableId: 't1',
        x: 24,
        y: 30,
        width: 80,
        height: 80,
        shape: TablePlanShape.circle,
      ),
      const TablePlacement(
        tableId: 't2',
        x: 180,
        y: 30,
        width: 160,
        height: 60,
        shape: TablePlanShape.oval,
      ),
      const TablePlacement(tableId: 't3', x: 420, y: 30, width: 90, height: 70),
      const TablePlacement(
        tableId: 't4',
        x: 600,
        y: 30,
        width: 48,
        height: 48,
        shape: TablePlanShape.circle,
      ),
      const TablePlacement(
        tableId: 't5',
        x: 750,
        y: 30,
        width: 200,
        height: 160,
      ),
    ];
    final saved = TableLayout(width: 1200, height: 800, tables: placements);
    final taps = <String>[];
    for (final textScale in [1.0, 2.0]) {
      await pump(
        tester,
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: RepaintBoundary(
              key: capture,
              child: SpatialTablePlan(
                layout: saved,
                bottomInset: 80,
                tables: [for (final p in placements) planTable(p.tableId)],
                tableBuilder: (table, p) => PlanTableCard(
                  placement: p!,
                  table: table,
                  totals: (
                    guests: 3,
                    amount: 2500,
                    pendingBills: 2,
                    openedAt: DateTime(2026, 12, 1, 12),
                  ),
                  now: DateTime(2026, 12, 1, 12, 20),
                  currency: 'USD',
                  status: table['id'] == 't2' ? 'vacant' : 'occupied',
                  colors: const {'vacant': '#f5f5f5'},
                  onTap: () => taps.add(table['id'] as String),
                ),
              ),
            ),
          ),
        ),
        size: const Size(1800, 900),
        theme: AppTheme.light,
      );
      final viewport = tester.getSize(
        find.byKey(const ValueKey('table-plan-horizontal')),
      );
      final circle = tester.getRect(find.byKey(const ValueKey('placement-t1')));
      final dock = tester.getRect(
        find.byKey(const ValueKey('table-plan-floating-dock')),
      );
      final canvas = tester.getRect(
        find.byKey(const ValueKey('saved-table-plan')),
      );
      expect(dock.center.dy, closeTo(canvas.center.dy, .01));
      expect(dock.right, closeTo(canvas.right - 12, .01));
      final scrollViewport = tester.getRect(
        find.byKey(const ValueKey('table-plan-vertical')),
      );
      expect(
        scrollViewport.bottom,
        closeTo(tester.getRect(find.byKey(capture)).bottom, .01),
      );
      expect(circle.width, closeTo(80 * viewport.width / 1200, .01));
      expect(circle.height, closeTo(circle.width, .01));
      expect(tester.widget<Text>(find.text('T1')).style!.fontSize, 16);
      await tester.tap(find.text('T1'));
      expect(taps.last, 't1');
      expect(tester.takeException(), isNull);
      if (textScale == 1) {
        await tester.runAsync(() async {
          final image =
              await (capture.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('build/table-plan-preview').create(recursive: true);
          await File('build/table-plan-preview/saved-plan.png')
              .writeAsBytes(png!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
  });
}
