import 'dart:async';

import 'package:emenu_pos/shared/register_app_bar.dart';
import 'package:emenu_pos/shared/window_fullscreen.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<String> calls;
  late bool nativeFullscreen;
  late int errors;

  setUp(() {
    calls = [];
    nativeFullscreen = false;
    errors = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WindowFullscreen.channel, (call) async {
          calls.add(call.method);
          if (call.method == 'toggleFullscreen') {
            nativeFullscreen = !nativeFullscreen;
          }
          return nativeFullscreen;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WindowFullscreen.channel, null);
    Get.reset();
  });

  Widget app({String language = 'en', Widget? home}) => GetMaterialApp(
    locale: Locale(language),
    translations: PosTranslations(),
    builder: (_, child) =>
        WindowFullscreen(onError: () => errors++, child: child!),
    home:
        home ??
        Scaffold(
          body: Column(
            children: [
              RegisterAppBar(
                title: const Text('Table plan'),
                actions: [
                  IconButton(
                    onPressed: () {},
                    icon: const Icon(Icons.grid_view),
                  ),
                  IconButton(
                    onPressed: () {},
                    icon: const Icon(Icons.more_vert),
                  ),
                ],
              ),
              const TextField(),
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(content: TextField()),
                  ),
                  child: const Text('Dialog'),
                ),
              ),
            ],
          ),
        ),
  );

  void windowsTest(String description, WidgetTesterCallback callback) =>
      testWidgets(
        description,
        callback,
        variant: TargetPlatformVariant({TargetPlatform.windows}),
      );

  windowsTest('F11 toggles fullscreen without adding a toolbar icon', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen), findsNothing);
    expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(nativeFullscreen, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(nativeFullscreen, isFalse);
    expect(find.byIcon(Icons.fullscreen), findsNothing);
    expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
    expect(errors, 0);
  });

  windowsTest('F11 works in text fields and dialogs without repeating', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Coffee');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.f11);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(calls.where((call) => call == 'toggleFullscreen'), hasLength(1));
    expect(find.text('Coffee'), findsOneWidget);
    await tester.tap(find.text('Dialog'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(nativeFullscreen, isFalse);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(errors, 0);
  });

  windowsTest(
    'modified F11 is ignored and the handler is removed on disposal',
    (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(calls, ['isFullscreen']);
      await tester.pumpWidget(const SizedBox());
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      expect(calls, ['isFullscreen']);
    },
  );

  windowsTest('F11 exits an already fullscreen window after mounting', (
    tester,
  ) async {
    nativeFullscreen = true;
    await tester.pumpWidget(app(language: 'km'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(nativeFullscreen, isFalse);
  });

  windowsTest(
    'F11 stays available at desktop and compact widths without icons',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1100, 700);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.fullscreen), findsNothing);
      tester.view.physicalSize = const Size(600, 700);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.fullscreen), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      await tester.pumpAndSettle();
      expect(nativeFullscreen, isTrue);
      expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
      tester.view.physicalSize = const Size(1100, 700);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.fullscreen_exit), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      expect(nativeFullscreen, isFalse);
    },
  );

  windowsTest('native failures leave F11 usable for another attempt', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WindowFullscreen.channel, (call) async {
          throw PlatformException(code: 'window_fullscreen');
        });
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(nativeFullscreen, isFalse);
    expect(errors, 1);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WindowFullscreen.channel, (_) async {
          nativeFullscreen = true;
          return true;
        });
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(nativeFullscreen, isTrue);
  });

  windowsTest('rapid input cannot start overlapping native transitions', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    final pending = Completer<bool>();
    var toggles = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(WindowFullscreen.channel, (_) {
          toggles++;
          return pending.future;
        });
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    expect(toggles, 1);
    pending.complete(true);
    await tester.pumpAndSettle();
    expect(errors, 0);
  });

  testWidgets('Android has no desktop button or F11 window handling', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.fullscreen), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    expect(calls, isEmpty);
    expect(errors, 0);
  });
}
