import 'dart:async';

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/widgets/catalog_product_grid.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/shared/mobile_pull_to_refresh.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

class _CatalogRegister extends RegisterController {
  _CatalogRegister(super.database);

  int menuReads = 0;

  @override
  Future<bool> reloadMenu() async {
    menuReads++;
    return true;
  }
}

void main() {
  final mobile = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });
  final desktop = TargetPlatformVariant({
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  });

  testWidgets('pulling an empty viewport awaits one refresh', (tester) async {
    var calls = 0;
    final done = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobilePullToRefresh(
            scrollable: false,
            onRefresh: () {
              calls++;
              return done.future;
            },
            child: const Center(child: Text('No sales')),
          ),
        ),
      ),
    );
    Future<void> pull() async {
      await tester.dragFrom(const Offset(120, 80), const Offset(0, 340));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await pull();
    expect(calls, 1);
    await pull();
    expect(calls, 1);
    done.complete();
    await tester.pumpAndSettle();
    await pull();
    expect(calls, 2);
    await tester.pumpAndSettle();
  }, variant: mobile);

  testWidgets('pulling an empty Sell catalog reloads the menu', (tester) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    addTearDown(Get.reset);
    final register = _CatalogRegister(db);
    register.snapshot.value = {
      'context': {
        'business': {'currency': 'USD'},
        'profile': {'config': {}},
      },
      'catalog': {'products': [], 'nodes': []},
    };
    Get.put(SaleController(register.sales));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: CatalogProductGrid())),
    );
    await tester.dragFrom(const Offset(120, 80), const Offset(0, 340));
    await tester.pumpAndSettle();
    expect(register.menuReads, 1);
    await tester.pumpWidget(const SizedBox());
  }, variant: mobile);

  testWidgets(
    'short lists inside a horizontal table refresh only on a vertical pull',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MobilePullToRefresh(
              onRefresh: () async {
                calls++;
              },
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: 1400,
                  height: 500,
                  child: ListView(
                    primary: false,
                    children: const [ListTile(title: Text('One bill'))],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.dragFrom(const Offset(400, 150), const Offset(-250, 0));
      await tester.pumpAndSettle();
      expect(calls, 0);
      await tester.dragFrom(const Offset(180, 80), const Offset(0, 330));
      await tester.pumpAndSettle();
      expect(calls, 1);
    },
    variant: mobile,
  );

  testWidgets('a phone-sized desktop window keeps its usual scrolling', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 700);
    addTearDown(tester.view.reset);
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobilePullToRefresh(
            onRefresh: () async {
              calls++;
            },
            child: ListView(children: const [Text('Sale')]),
          ),
        ),
      ),
    );
    expect(find.byType(RefreshIndicator), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(calls, 0);
  }, variant: desktop);
}
