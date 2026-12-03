import 'package:emenu_pos/shared/register_navigation_rail.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  tearDown(Get.reset);

  testWidgets(
    'short rail keeps More and profile visible and restores on resize',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 960);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final actions = <String>[];
      RegisterRailItem item(String label, IconData icon) => RegisterRailItem(
        icon: Icon(icon),
        label: label,
        selected: false,
        onTap: () => actions.add(label),
      );
      const utilities = [
        ('Customer display', Icons.connected_tv_outlined),
        ('Settings', Icons.settings_outlined),
        ('Lock', Icons.lock_outline),
      ];
      await tester.pumpWidget(
        GetMaterialApp(
          translations: PosTranslations(),
          locale: const Locale('en'),
          home: Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: 60,
                  child: RegisterNavigationRail(
                    header: const [SizedBox(height: 100)],
                    destinations: [
                      for (var i = 0; i < 7; i++)
                        item('Primary $i', Icons.store),
                    ],
                    footer: [
                      for (final (label, icon) in utilities) item(label, icon),
                    ],
                    overflowMenu: [
                      for (final (label, icon) in [
                        ...utilities,
                        ('Switch user', Icons.switch_account_outlined),
                      ])
                        MenuItemButton(
                          leadingIcon: Icon(icon),
                          onPressed: () => actions.add(label),
                          child: Text(label),
                        ),
                    ],
                    profile: item('Profile', Icons.person_outline),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('register-rail-more')), findsNothing);
      expect(find.byTooltip('Customer display').hitTestable(), findsOneWidget);

      tester.view.physicalSize = const Size(1100, 480);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.more_horiz).hitTestable(), findsOneWidget);
      expect(find.byTooltip('Profile').hitTestable(), findsOneWidget);
      for (final (label, _) in utilities) {
        expect(find.byTooltip(label), findsNothing);
      }
      await tester.tap(find.byTooltip('Profile'));
      expect(actions, ['Profile']);

      for (final label in [
        'Customer display',
        'Settings',
        'Switch user',
        'Lock',
      ]) {
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(MenuItemButton, label));
        await tester.pumpAndSettle();
        expect(actions.last, label);
      }
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Primary 6').hitTestable(), findsOneWidget);
      expect(find.byTooltip('Profile').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(1100, 960);
      await tester.pumpAndSettle();
      expect(find.byTooltip('More'), findsNothing);
      for (final (label, _) in utilities) {
        expect(find.byTooltip(label).hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    },
  );
}
