import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/widgets/desktop_sale_action_widget.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/shared/seating_labels.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'register_authority_test.dart' as fixture;

void main() {
  tearDown(Get.reset);

  testWidgets('long dock labels use ellipses and retain full tooltips', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final snapshot = fixture.snapshot('morning');
    snapshot['context']['allowed_sale_types'] = [
      {'code': 'dine_in'},
    ];
    final register = RegisterController(database)..snapshot.value = snapshot;
    register.sales.pinnedDockActions.assignAll([
      'sale_change_merge_table',
      'change_sale_type',
    ]);
    Get.put(SaleController(register.sales));

    await tester.pumpWidget(
      GetMaterialApp(
        translations: PosTranslations(),
        locale: const Locale('en'),
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 640,
              child: SeatingLabels(
                useRooms: true,
                child: DesktopSaleActionWidget(),
              ),
            ),
          ),
        ),
      ),
    );

    for (final label in ['Change/Merge Room', 'Change sale type']) {
      final text = tester.renderObject<RenderParagraph>(find.text(label));
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.didExceedMaxLines, isTrue);
      expect(find.byTooltip(label), findsOneWidget);
    }
    final more = tester.renderObject<RenderParagraph>(find.text('More'));
    expect(more.didExceedMaxLines, isFalse);
  });
}
