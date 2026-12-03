import 'package:emenu_pos/shared/dialog_action_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'dialog actions use available width, wrap long labels, and keep the original tap targets',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
      final keys = List.generate(3, (i) => ValueKey(i));
      int? choice;
      Future<void> show(
        double width,
        double scale,
        TextDirection direction,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: Directionality(
                  textDirection: direction,
                  child: MediaQuery(
                    data: MediaQueryData(
                      size: const Size(900, 800),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: SizedBox(
                      width: width,
                      child: DialogActionBar(
                        reverseWhenStacked: true,
                        children: [
                          TextButton(
                            key: keys[0],
                            onPressed: () => choice = 0,
                            child: const Text('Cancel'),
                          ),
                          OutlinedButton(
                            key: keys[1],
                            onPressed: null,
                            child: const Text('ទូទាត់ដោយមិនបោះពុម្ព'),
                          ),
                          FilledButton.icon(
                            key: keys[2],
                            onPressed: () => choice = 2,
                            icon: const Icon(Icons.print_outlined),
                            label: const Text('Pay & Print'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Rect button(int i) => tester.getRect(find.byKey(keys[i]));
      await show(1100, 1, TextDirection.ltr);
      expect(button(0).right, lessThan(button(1).left));
      expect(button(1).right, lessThan(button(2).left));
      await show(1100, 1, TextDirection.rtl);
      expect(button(2).right, lessThan(button(1).left));
      await show(260, 1.5, TextDirection.ltr);
      for (final index in [0, 1, 2]) {
        expect(button(index).width, 260);
      }
      expect(button(1).top - button(2).bottom, 8);
      expect(button(0).top - button(1).bottom, 8);
      await tester.tap(find.byKey(keys[1]));
      expect(choice, isNull);
      await tester.tap(find.byKey(keys[2]));
      expect(choice, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
