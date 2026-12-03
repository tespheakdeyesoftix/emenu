import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/customer_display/customer_display.dart';
import 'package:emenu_pos/features/customer_display/customer_display_controller.dart';
import 'package:emenu_pos/features/customer_display/customer_display_models.dart';
import 'package:emenu_pos/features/customer_display/customer_display_platform.dart';
import 'package:emenu_pos/features/customer_display/customer_display_service.dart';
import 'package:emenu_pos/features/customer_display/customer_display_settings_controller.dart';
import 'package:emenu_pos/features/customer_display/widgets/customer_display_appearance_editor.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'register_authority_test.dart' as fixture;

class _NoDisplay extends CustomerDisplayPlatform {
  @override
  Future<List<CustomerScreen>> screens() async => [];
  @override
  Future<void> open(String id) async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> publish(Json snapshot) async {}
  @override
  void dispose() {}
}

class _SettingsService extends CustomerDisplayService {
  _SettingsService(super.register) : super(platform: _NoDisplay());
  @override
  Future<Json> request({Json? body}) async => {
    'settings': body?['settings'] ?? settings.toJson(),
    'version': 1,
  };
}

Json _data(CustomerDisplayAppearance appearance, String mode) => {
  'mode': mode,
  'business': 'The Garden Café',
  'language': 'en',
  'currency': 'USD',
  'settings': CustomerDisplaySettings(
    enabled: true,
    appearance: appearance,
  ).toJson(),
  'lines': [
    {
      'name': 'Signature coffee',
      'quantity': 2,
      'details': 'Large · Oat milk',
      'total': 800,
    },
  ],
  'subtotal': 800,
  'tax': 80,
  'discount': 0,
  'total': 880,
  'payment': {
    'name': 'ABA Bank',
    'amount': 880,
    'currency': 'USD',
    'qr': '/missing-demo-qr.png',
  },
  'success': {
    'total': 880,
    'currency': 'USD',
    'received': {'USD': 1000},
    'change': {'USD': 120},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;
  test(
    'saved appearance restores from disk in a fresh offline register',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'display-theme-restart-',
      );
      final file = File('${folder.path}/register.sqlite');
      final first = RegisterDatabase(NativeDatabase(file));
      await fixture.prepare(first);
      final register = RegisterController(first);
      register.installation.value = await first.installation();
      register.operator.value =
          (await first.select(first.registerOperators).get()).firstWhere(
            (row) => row.id == 'owner',
          );
      register.applyProfileSnapshot(
        await first.readSnapshot(fixture.profileId),
      );
      final appearance = const CustomerDisplayAppearance()
          .preset('midnight')
          .change('font_scale', 1.25)
          .change('item_size', 28)
          .change('heading_font', 'noto_khmer');
      final saved = CustomerDisplaySettings(
        enabled: true,
        appearance: appearance,
      );
      final service = _SettingsService(register);
      await service.save(saved, 1);
      expect(service.settings.toJson(), saved.toJson());
      await service.shutdown();
      await first.close();

      final reopened = RegisterDatabase(NativeDatabase(file));
      final restored = RegisterController(reopened);
      restored.installation.value = await reopened.installation();
      restored.operator.value =
          (await reopened.select(reopened.registerOperators).get()).firstWhere(
            (row) => row.id == 'owner',
          );
      restored.applyProfileSnapshot(
        await reopened.readSnapshot(fixture.profileId),
      );
      restored.stage.value = RegisterStage.ready;
      restored.online.value = false;
      final nextService = Get.put<CustomerDisplayService>(
        CustomerDisplayService(restored, platform: _NoDisplay()),
      );
      final display = Get.put(CustomerDisplayController(nextService));
      try {
        expect(nextService.settings.toJson(), saved.toJson());
        final projected = CustomerDisplaySettings.fromJson(
          display.snapshot['settings'],
        );
        expect(projected.appearance.matchesPreset('midnight'), isTrue);
        expect(projected.appearance.number('font_scale'), 1.25);
        expect(projected.appearance.number('item_size'), 28);
        expect(projected.appearance.text('heading_font'), 'noto_khmer');
      } finally {
        await display.shutdown();
        await Get.deleteAll(force: true);
        Get.reset();
        await reopened.close();
        await folder.delete(recursive: true);
      }
    },
  );
  setUpAll(() async {
    timezones.initializeTimeZones();
    for (final entry in {
      'Noto Sans': 'NotoSans-Regular.ttf',
      'Battambang': 'Battambang-Regular.ttf',
      'Arimo': 'Arimo.ttf',
      'Moul': 'Moul-Regular.ttf',
    }.entries) {
      await (FontLoader(
        entry.key,
      )..addFont(rootBundle.load('assets/fonts/${entry.value}'))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  test(
    'presets reset palette while preserving typography and custom messages',
    () {
      final custom = CustomerDisplayAppearance.fromJson({
        'item_size': 32,
        'message_welcome': 'Our café',
        'primary': '#aabbcc',
      });
      expect(custom.text('primary'), '#AABBCC');
      final night = custom.preset('midnight');
      expect(night.matchesPreset('midnight'), isTrue);
      expect(night.number('item_size'), 32);
      expect(night.text('message_welcome'), 'Our café');
      expect(night.preset('garden').text('primary'), '#124D42');
      expect(
        CustomerDisplayAppearance.fromJson({'font_scale': 99})
            .number('font_scale'),
        1.8,
      );
    },
  );
  test('configuration serializes URLs only and drops binary and local preview data', () {
    final settings = CustomerDisplaySettings.fromJson({
      'media': [
        {
          'url': 'https://example.test/photo.png',
          'type': 'image',
          'bytes': [1, 2],
          'path': 'C:/cache/photo.png',
          'base64': 'secret',
        },
        {'url': 'data:image/png;base64,secret', 'type': 'image'},
      ],
      'bank_qr': {'bank': '/media/bank-image', 'invalid': 'file:///tmp/qr.png'},
      'appearance': {
        'logo_url': '/media/logo-image',
        'background_image_url': 'https://example.test/background.jpg',
        'preview_path': 'C:/cache/background.jpg',
        'image_bytes': [1, 2, 3],
      },
    }).toJson();
    expect(settings['media'], [
      {'url': 'https://example.test/photo.png', 'type': 'image'},
    ]);
    expect(settings['bank_qr'], {'bank': '/media/bank-image'});
    final encoded = jsonEncode(settings);
    for (final prohibited in [
      'C:/cache',
      'base64',
      'image_bytes',
      'preview_path',
      'secret',
      'file:///',
    ]) {
      expect(encoded, isNot(contains(prohibited)));
    }
    expect(settings['appearance']['logo_url'], '/media/logo-image');
    expect(
      CustomerDisplayAppearance.fromJson({
        'logo_url': 'data:image/png;base64,secret',
      }).text('logo_url'),
      '',
    );
  });

  for (final preset in customerDisplayAppearancePresets.keys) {
    for (final mode in ['idle', 'order', 'payment', 'success']) {
      for (final size in [const Size(480, 320), const Size(1366, 768)]) {
        testWidgets('$preset $mode fits $size', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final appearance = const CustomerDisplayAppearance().preset(preset);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: RepaintBoundary(
                  key: const ValueKey('style-capture'),
                  child: CustomerDisplayView(
                    data: _data(appearance, mode),
                    preview: true,
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          expect(tester.takeException(), isNull);
          if (mode == 'payment') {
            final qr = tester.widget<Container>(
              find.byKey(const ValueKey('customer-payment-qr')),
            );
            expect(qr.color, Colors.white);
            expect((qr.padding! as EdgeInsets).left, greaterThanOrEqualTo(12));
          }
          if (const bool.fromEnvironment('CUSTOMER_DISPLAY_CAPTURE') &&
              size.width > 1000 &&
              mode == 'order' &&
              ['midnight', 'royal'].contains(preset)) {
            final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('style-capture')),
            );
            await tester.runAsync(() async {
              final image = await boundary.toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final folder = await Directory('build/customer-display-preview')
                  .create(recursive: true);
              await File('${folder.path}/theme-$preset.png')
                  .writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }
  for (final mode in ['idle', 'order', 'payment', 'success']) {
    testWidgets('maximum custom sizes remain scrollable on compact $mode', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(480, 320);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final appearance = CustomerDisplayAppearance.fromJson({
        for (final field in customerDisplayAppearanceFields.entries)
          if (field.value['kind'] == 'number') field.key: field.value['max'],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomerDisplayView(
              data: _data(appearance, mode),
              preview: true,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'custom text sizes, labels, visibility, colors and column position render',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final a = CustomerDisplayAppearance.fromJson({
        'background': '#123456',
        'item_size': 30,
        'body_font': 'arimo',
        'message_order': 'Your delicious choices',
        'show_quantities': false,
        'show_prices': false,
        'show_modifiers': false,
        'show_subtotal': false,
        'show_tax': false,
        'order_position': 'left',
        'border_width': 3,
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomerDisplayView(data: _data(a, 'order'), preview: true),
          ),
        ),
      );
      expect(
        tester
            .widget<ColoredBox>(
              find.byKey(const ValueKey('customer-display-background')),
            )
            .color,
        const Color(0xFF123456),
      );
      final item = tester.widget<Text>(find.text('Signature coffee'));
      expect(item.style!.fontSize, 30);
      expect(item.style!.fontFamily, 'Arimo');
      expect(find.text('Your delicious choices'), findsOneWidget);
      expect(find.text('Large · Oat milk'), findsNothing);
      expect(find.text('2'), findsNothing);
      expect(find.text('\$8.00'), findsNothing);
      expect(
        tester.getCenter(find.byKey(const ValueKey('customer-order-card'))).dx,
        lessThan(683),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'appearance editor updates draft preview and resets style without losing media',
    (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      await fixture.prepare(db);
      final register = RegisterController(db);
      register.installation.value = await db.installation();
      register.operator.value = (await db.select(db.registerOperators).get())
          .firstWhere((row) => row.id == 'owner');
      final state = fixture.snapshot('morning');
      state['context']['profile']['config'] = {
        ...fixture.config,
        'customer_display': const CustomerDisplaySettings(
          enabled: true,
          media: [
            {'url': 'https://example.test/promo.png', 'type': 'image'},
          ],
        ).toJson(),
      };
      register.applyProfileSnapshot(state);
      final service = _SettingsService(register);
      final c = Get.put(CustomerDisplaySettingsController(service));
      addTearDown(() async {
        await Get.deleteAll(force: true);
        Get.reset();
        await service.shutdown();
        await db.close();
      });
      tester.view.physicalSize = const Size(900, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CustomerDisplayAppearanceEditor(
                controller: c,
                previewBase: _data(const CustomerDisplayAppearance(), 'order'),
                onFullScreenPreview: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Midnight'));
      await tester.pumpAndSettle();
      expect(c.draft.value.appearance.matchesPreset('midnight'), isTrue);
      await tester.ensureVisible(find.text('Text sizes'));
      await tester.tap(find.text('Text sizes'));
      await tester.pumpAndSettle();
      final slider = find.byKey(const ValueKey('appearance-item_size'));
      await tester.ensureVisible(slider);
      await tester.drag(slider, const Offset(120, 0));
      await tester.pumpAndSettle();
      expect(c.draft.value.appearance.number('item_size'), greaterThan(20));
      c.changeAppearance('message_welcome', 'Welcome to our café');
      c.previewMode.value = 'idle';
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(CustomerDisplayView),
          matching: find.text('Welcome to our café'),
        ),
        findsOneWidget,
      );
      c.resetAppearance();
      await tester.pumpAndSettle();
      expect(c.draft.value.appearance.isDefault, isTrue);
      expect(c.draft.value.media, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
