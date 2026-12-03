import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/shared/forms/category_picker_field.dart';
import 'package:emenu_pos/ui/translations.dart';

void main() {
  for (final width in [390.0, 1000.0]) {
    testWidgets(
      'category picker browses, selects parents, and searches full paths at width $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 780);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        String? selected;
        await tester.pumpWidget(
          GetMaterialApp(
            theme: AppTheme.light,
            locale: const Locale('en'),
            translations: PosTranslations(),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => CategoryPickerField(
                  categories: const [
                    {'id': 'food', 'name': 'Food'},
                    {'id': 'bakes', 'name': 'Bakery', 'parent_id': 'food'},
                    {'id': 'sweets', 'name': 'Sweets', 'parent_id': 'bakes'},
                    {'id': 'gifts', 'name': 'Gifts'},
                    {
                      'id': 'gift-sweets',
                      'name': 'Sweets',
                      'parent_id': 'gifts',
                    },
                  ],
                  value: selected,
                  onChanged: (id) => setState(() => selected = id),
                ),
              ),
            ),
          ),
        );
        Future<void> open() async {
          await tester.tap(find.byType(CategoryPickerField));
          await tester.pumpAndSettle();
          expect(
            find.byType(width < 600 ? BottomSheet : Dialog),
            findsOneWidget,
          );
        }

        Future<void> tap(String label) async {
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
        }

        await open();
        expect(find.text('Sweets'), findsNothing);
        await tap('Food');
        await tap('Bakery');
        await tap('Select');
        expect(selected, 'bakes');
        expect(find.text('Food › Bakery'), findsOneWidget);
        await open();
        expect(find.text('Bakery'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'sweets');
        await tester.pumpAndSettle();
        expect(find.text('Food › Bakery › Sweets'), findsOneWidget);
        expect(find.text('Gifts › Sweets'), findsOneWidget);
        await tap('Gifts › Sweets');
        expect(selected, 'gift-sweets');
        await open();
        await tester.enterText(find.byType(TextField), 'no match');
        await tester.pumpAndSettle();
        expect(find.text('No matching categories'), findsOneWidget);
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
        expect(selected, 'gift-sweets');
        expect(tester.takeException(), isNull);
        Get.reset();
      },
    );
  }
}
