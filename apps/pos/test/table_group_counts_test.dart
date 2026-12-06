import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/table/table_plan_view.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_status_label.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  testWidgets(
    'table groups and status counts scroll with a narrow table grid',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(390, 640));
      final status = 'vacant'.obs;
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: GroupedTableCards(
              tables: [
                for (var index = 1; index <= 30; index++)
                  {
                    'id': 't$index',
                    'label': 'Table $index',
                    'group_id': 'main',
                    'group_name': 'Main Group',
                  },
                {
                  'id': 'p1',
                  'label': 'Patio Table',
                  'group_id': 'patio',
                  'group_name': 'Patio',
                },
              ],
              totals: const {},
              pendingBills: const {},
              currency: 'USD',
              configuredColors: const {},
              tableStatus: (_) => status.value,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final group = find.text('Main Group').hitTestable();
      final vacant = find.text('Vacant').hitTestable();
      final grid = find.byType(GridView);
      final dragStart = tester.getCenter(grid);
      expect(group, findsOneWidget);
      expect(vacant, findsOneWidget);
      expect(find.text('Table 1').hitTestable(), findsOneWidget);

      await tester.timedDragFrom(
        dragStart,
        const Offset(0, -350),
        const Duration(milliseconds: 700),
      );
      await tester.pumpAndSettle();
      expect(group, findsNothing);
      expect(vacant, findsNothing);
      expect(find.text('Table 1').hitTestable(), findsNothing);
      expect(find.text('Table 7').hitTestable(), findsOneWidget);

      await tester.timedDragFrom(
        dragStart,
        const Offset(0, 520),
        const Duration(milliseconds: 700),
      );
      await tester.pumpAndSettle();
      expect(group, findsOneWidget);
      expect(vacant, findsOneWidget);
      await tester.tap(find.text('Patio'));
      await tester.pumpAndSettle();
      expect(find.text('Patio Table'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'group tabs count tables and statuses count bills in the active group',
    (tester) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      final register = RegisterController(database);
      final service = register.sales;
      final tables = <Json>[
        {
          'id': 'U07',
          'name': 'U07',
          'group_id': 'main',
          'group_name': 'Main Group',
          'pending_sales': [
            {'id': 'one', 'status': 'submitted'},
            {'id': 'two', 'status': 'bill_requested'},
            {'id': 'three', 'status': 'bill_requested'},
          ],
        },
        {
          'id': 'U08',
          'name': 'U08',
          'group_id': 'main',
          'group_name': 'Main Group',
        },
        {
          'id': 'P01',
          'name': 'P01',
          'group_id': 'pool',
          'group_name': 'Pool',
          'pending_sales': [
            {'id': 'held', 'status': 'hold'},
          ],
        },
      ];
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: Obx(
              () => GroupedTableCards(
                tables: tables,
                totals: service.tableSaleTotals(tables),
                pendingBills: service.pendingTableBills(tables),
                currency: 'USD',
                configuredColors: const {},
                tableStatus: service.tableStatus,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Map<String, int> counts() => {
        for (final label in tester.widgetList<TableStatusLabel>(
          find.byType(TableStatusLabel),
        ))
          label.status: label.count,
      };
      String groupCount(String name) {
        final tab = find.ancestor(
          of: find.text(name),
          matching: find.byType(Tab),
        );
        final badge = tester.widget<Badge>(
          find.descendant(of: tab, matching: find.byType(Badge)),
        );
        return (badge.label! as Text).data!;
      }

      expect(groupCount('Main Group'), '2');
      expect(groupCount('Pool'), '1');
      expect(counts(), {
        'vacant': 1,
        'occupied': 1,
        'bill_requested': 2,
        'hold': 0,
        'booked': 0,
      });
      await tester.tap(find.text('Pool'));
      await tester.pumpAndSettle();
      expect(counts(), {
        'vacant': 0,
        'occupied': 0,
        'bill_requested': 0,
        'hold': 1,
        'booked': 0,
      });

      // A local update supersedes the remote copy, without double counting it.
      register.heldBills.add(
        HeldBill(
          id: 'held',
          profileId: 'front',
          tableId: 'P01',
          payload: '{"status":"bill_requested"}',
          revision: 2,
          updatedAt: DateTime.utc(2026, 11, 26),
        ),
      );
      await tester.pumpAndSettle();
      expect(counts(), {
        'vacant': 0,
        'occupied': 0,
        'bill_requested': 1,
        'hold': 0,
        'booked': 0,
      });

      final tabs = find.byType(TabBar);
      final status = find.byType(TableStatusLabel).first;
      expect(
        tester.getTopLeft(status).dy,
        greaterThan(tester.getBottomLeft(tabs).dy),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1500, 800));
      await tester.pumpAndSettle();
      expect(
        tester.getCenter(status).dy,
        closeTo(tester.getCenter(tabs).dy, 1),
      );
      expect(
        tester.getTopLeft(status).dx,
        greaterThan(tester.getTopRight(tabs).dx),
      );
      expect(counts()['bill_requested'], 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
