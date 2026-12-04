import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/manages/manage_sreen.dart';
import 'package:emenu_pos/features/manages/table_management/create_table_widget.dart';
import 'package:emenu_pos/features/manages/table_management/edit_table_widget.dart';
import 'package:emenu_pos/features/manages/table_management/manage_table_screen.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/table_plan/table_plan_controller.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/table_plan_fixture.dart';

void main() {
  late RegisterDatabase database;
  late RegisterController register;
  late MemoryTablePlanApi api;
  late TablePlanController plan;

  setUp(() {
    database = RegisterDatabase(NativeDatabase.memory());
    api = MemoryTablePlanApi()..tableRows.add(planTable('t2', group: 'empty'));
    plan = Get.put(api.controller(), permanent: true);
    register = RegisterController(database)
      ..stage.value = RegisterStage.ready
      ..installation.value = const RegisterInstallation(
        id: 1,
        apiOrigin: 'https://pos.example.test',
        businessSlug: 'shop',
        businessId: 'shop',
        branchId: 'branch',
        profileId: 'front',
      )
      ..operator.value = const RegisterOperator(
        id: 'owner',
        email: 'owner@example.test',
        displayName: 'Owner',
        role: 'owner',
        failedPins: 0,
        accessRevoked: false,
      )
      ..snapshot.value = {
        'context': {
          'profile': {
            'config': {'table_mode': 'optional'},
          },
          'capabilities': {
            'table_layout_config': true,
            'table_creation': true,
            'table_group_management': true,
            'table_management': true,
            'table_reactivation': true,
          },
        },
        'tables': api.tableRows.toList(),
      };
  });

  tearDown(() async {
    Get.reset();
    await database.close();
  });

  Future<void> mount(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: Scaffold(body: ManageScreen(register: register)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'mobile management uses counted chips and adds groups and tables',
    (tester) async {
      await mount(tester, const Size(390, 844));
      await tap(tester, find.text('Table management'));
      expect(find.byType(ManageTableScreen), findsOneWidget);
      final main = find.widgetWithText(ChoiceChip, 'Main · 1');
      final other = find.widgetWithText(ChoiceChip, 'Empty group · 1');
      expect(tester.widget<ChoiceChip>(main).selected, isTrue);
      expect(find.text('T1'), findsOneWidget);
      await tap(tester, other);
      expect(tester.widget<ChoiceChip>(other).selected, isTrue);
      expect(find.text('T1'), findsNothing);
      expect(find.text('T2'), findsOneWidget);

      await tap(tester, find.byTooltip('Add New Group'));
      await tester.enterText(find.byType(TextFormField), 'Terrace');
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      final terrace = find.widgetWithText(ChoiceChip, 'Terrace · 0');
      await tester.ensureVisible(terrace);
      expect(tester.widget<ChoiceChip>(terrace).selected, isTrue);
      final newGroup = plan.selected.value!.id;

      await tap(
        tester,
        find.widgetWithText(FloatingActionButton, 'Create table'),
      );
      expect(
        tester
            .widget<CreateTableWidget>(find.byType(CreateTableWidget))
            .initialGroup,
        newGroup,
      );
      await tester.enterText(find.byType(TextFormField), 'P01');
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(api.tableCreates.single.body['group_id'], newGroup);
      expect(find.widgetWithText(ChoiceChip, 'Terrace · 1'), findsOneWidget);
      final row = find.byKey(const ValueKey('manage-table-P01'));
      await tap(
        tester,
        find.descendant(
          of: row,
          matching: find.byWidgetPredicate(
            (widget) => widget is PopupMenuButton,
          ),
        ),
      );
      await tap(tester, find.text('Delete table'));
      expect(find.textContaining('has no linked transactions'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Delete'));
      expect(api.tableRemovals, [(id: 'P01', mode: 'delete')]);
      expect(row, findsNothing);
      expect(terrace, findsOneWidget);
      await tap(tester, find.text('Disabled tables'));
      expect(row, findsNothing);
      expect(find.text('No disabled tables in this group.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('desktop sidebar filters tables and restores a disabled table', (
    tester,
  ) async {
    final layout = planLayout();
    api.groupRows[0] = planGroup(
      'main',
      layout: layout.copyWith(
        tables: [layout.tables.single.copyWith(backgroundColor: '#D9B99B')],
      ),
    );
    api.tableRows[1]['layout_appearance'] = {'background_color': '#173251'};
    await mount(tester, const Size(1200, 850));
    await tap(tester, find.text('Table management'));
    final sidebar = find.byKey(const ValueKey('manage-table-group-sidebar'));
    expect(sidebar, findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
    final placed = find.byKey(const ValueKey('manage-table-t1'));
    Color? background(Finder card) =>
        tester.element(card).findAncestorWidgetOfExactType<Material>()?.color;
    expect(background(placed), const Color(0xffd9b99b));
    expect(tester.widget<ListTile>(placed).textColor, Colors.black);

    await tap(tester, find.widgetWithText(ListTile, 'Empty group'));
    final row = find.byKey(const ValueKey('manage-table-t2'));
    expect(tester.getRect(sidebar).right, lessThan(tester.getRect(row).left));
    expect(background(row), const Color(0xff173251));
    expect(tester.widget<ListTile>(row).textColor, Colors.white);

    await tap(tester, row);
    expect(find.byType(EditTableWidget), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'B02');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    expect(find.widgetWithText(ListTile, 'B02'), findsOneWidget);
    expect(
      api.tableRows.singleWhere((row) => row['id'] == 't2')['code'],
      'B02',
    );

    api.linkedTables.add('t2');
    await tap(tester, row);
    await tap(tester, find.byKey(const ValueKey('edit-table-delete')));
    expect(find.textContaining('has a linked booking'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Disable table'));
    expect(api.tableRemovals, [(id: 't2', mode: 'disable')]);
    expect(row, findsNothing);
    expect(register.tables.any((table) => table['id'] == 't2'), isFalse);
    expect(find.byType(EditTableWidget), findsNothing);

    await tap(tester, find.text('Disabled tables'));
    expect(find.widgetWithText(ListTile, 'B02'), findsOneWidget);
    expect(background(row), const Color(0xff173251));
    expect(
      api.tableRows.singleWhere((row) => row['id'] == 't2')['is_active'],
      0,
    );
    await tap(tester, find.widgetWithText(TextButton, 'Re-enable'));
    expect(api.tableReactivations, ['t2']);
    expect(row, findsNothing);
    expect(find.text('No disabled tables in this group.'), findsOneWidget);
    expect(api.linkedTables, contains('t2'));
    await tap(tester, find.text('Active tables'));
    expect(find.widgetWithText(ListTile, 'B02'), findsOneWidget);
    expect(background(row), const Color(0xff173251));
    expect(plan.activeTables.single['is_active'], 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the management card follows existing table-plan access', (
    tester,
  ) async {
    register.operator.value = register.operator.value!.copyWith(
      role: 'manager',
    );
    await mount(tester, const Size(390, 844));
    expect(find.text('Product management'), findsOneWidget);
    expect(find.text('Table management'), findsNothing);
    expect(plan.editing.value, isFalse);
  });
}
