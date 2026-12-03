import 'package:emenu_pos/shared/register_app_bar.dart';
import 'package:emenu_pos/shared/window_fullscreen.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows fullscreen fills the display and restores the window', (
    tester,
  ) async {
    final errors = <String>[];
    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('en'),
        translations: PosTranslations(),
        builder: (_, child) => WindowFullscreen(
          onError: () => errors.add('fullscreen failed'),
          child: child!,
        ),
        home: const Scaffold(
          body: Column(
            children: [
              RegisterAppBar(title: Text('Fullscreen check'), actions: []),
              TextField(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final originalSize = tester.view.physicalSize;
    expect(
      await WindowFullscreen.channel.invokeMethod<bool>('isFullscreen'),
      isFalse,
    );
    try {
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      await tester.pumpAndSettle();
      expect(
        await WindowFullscreen.channel.invokeMethod<bool>('isFullscreen'),
        isTrue,
      );
      expect(tester.view.physicalSize, isNot(originalSize));
      expect(find.byIcon(Icons.fullscreen), findsNothing);
      expect(find.byIcon(Icons.fullscreen_exit), findsNothing);

      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Keep this order');
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      await tester.pumpAndSettle();
      expect(
        await WindowFullscreen.channel.invokeMethod<bool>('isFullscreen'),
        isFalse,
      );
      expect(tester.view.physicalSize, originalSize);
      expect(find.text('Keep this order'), findsOneWidget);
      expect(errors, isEmpty);
    } finally {
      if (await WindowFullscreen.channel.invokeMethod<bool>('isFullscreen') ==
          true) {
        await WindowFullscreen.channel.invokeMethod<bool>('toggleFullscreen');
      }
    }
  });
}
