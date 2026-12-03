import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/app_language.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/customer_display/customer_display.dart';
import 'package:emenu_pos/features/customer_display/customer_display_controller.dart';
import 'package:emenu_pos/features/customer_display/customer_display_media.dart';
import 'package:emenu_pos/features/customer_display/customer_display_models.dart';
import 'package:emenu_pos/features/customer_display/customer_display_platform.dart';
import 'package:emenu_pos/features/customer_display/customer_display_service.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/ui/shared_widgets.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'register_authority_test.dart' as fixture;

class FakeDisplay extends CustomerDisplayPlatform {
  List<CustomerScreen> attached = [];
  final opened = <String>[];
  final states = <Json>[];
  int closes = 0;
  @override
  Future<List<CustomerScreen>> screens() async => attached;
  @override
  Future<void> open(String id) async {
    opened.add(id);
  }

  @override
  Future<void> close() async {
    closes++;
  }

  @override
  Future<void> publish(Json state) async {
    states.add(state);
  }

  @override
  void dispose() {}
}

void main() {
  timezones.initializeTimeZones();
  TestWidgetsFlutterBinding.ensureInitialized();
  Get.testMode = true;
  setUpAll(() async {
    await (FontLoader(
      'DisplayPreview',
    )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
    await (FontLoader(
      'Noto Sans',
    )..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))).load();
    await (FontLoader(
      'Battambang',
    )..addFont(rootBundle.load('assets/fonts/Battambang-Regular.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  test('settings tolerate old profiles and preserve configured settings', () {
    final defaults = CustomerDisplaySettings.fromJson(null);
    expect(defaults.enabled, isFalse);
    expect(defaults.autoLaunch, isFalse);
    expect(defaults.successSeconds, 6);
    final settings = CustomerDisplaySettings.fromJson({
      'enabled': true,
      'promotion_mode': 'video',
      'success_seconds': 50,
      'media': [
        {'type': 'video', 'url': 'https://example.test/promo.mp4'},
      ],
      'bank_qr': {'aba': 'https://example.test/qr.png'},
    });
    expect(settings.successSeconds, 7);
    expect(
      CustomerDisplaySettings.fromJson(settings.toJson()).toJson(),
      settings.toJson(),
    );
  });

  group('sale state and screen lifecycle', () {
    late RegisterDatabase db;
    late RegisterController register;
    late CustomerDisplayController display;
    late FakeDisplay platform;
    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      Get.locale = const Locale('en');
      AppLanguage.current.value = const Locale('en');
      db = RegisterDatabase(NativeDatabase.memory());
      await fixture.prepare(db);
      register = RegisterController(db);
      register.installation.value = await db.installation();
      register.operator.value = (await db.select(db.registerOperators).get())
          .firstWhere((row) => row.id == 'owner');
      final state = fixture.snapshot('morning');
      state['context']['profile']['config'] = {
        ...fixture.config,
        'table_mode': 'disabled',
        'customer_display': const CustomerDisplaySettings(enabled: true)
            .toJson(),
      };
      register.applyProfileSnapshot(state);
      register.stage.value = RegisterStage.ready;
      platform = FakeDisplay();
      final service = Get.put(
        CustomerDisplayService(register, platform: platform),
      );
      display = Get.put(CustomerDisplayController(service));
    });
    tearDown(() async {
      await display.shutdown();
      await Get.deleteAll(force: true);
      Get.reset();
      AppLanguage.current.value = null;
      Get.locale = null;
      await db.close();
    });

    testWidgets('language button immediately updates every public mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: Column(
              children: [
                const LanguageButton(),
                Expanded(
                  child: Obx(
                    () => CustomerDisplayView(
                      data: Map<String, dynamic>.from(display.snapshot),
                      preview: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final (mode, label) in [
        ('idle', 'welcome'),
        ('order', 'order'),
        ('payment', 'scan'),
        ('success', 'thank_you'),
      ]) {
        if (mode == 'order') {
          register.sales.cart.add(
            const CartLine(
              {
                'id': 'coffee',
                'price_minor': 100,
                'name': 'កាហ្វេ',
                'name_en': 'Coffee',
              },
              portion: {'label': 'ធំ', 'label_en': 'Large', 'price_minor': 100},
              modifiers: [
                {'label': 'ទឹកដោះគោ', 'label_en': 'Milk', 'price_minor': 0},
              ],
            ),
          );
        } else if (mode == 'payment') {
          register.sales.customerDisplayPayment.value = (
            id: 'aba',
            name: 'ABA',
            kind: 'qr',
            currency: 'USD',
            amount: 110,
          );
        } else if (mode == 'success') {
          register.sales.customerDisplayPayment.value = null;
          register.sales.customerDisplayCompleted.value =
              CustomerCheckoutCompleted(
                LocalSale(
                  id: 'language-paid',
                  profileId: fixture.profileId,
                  operatorId: 'owner',
                  createdAt: DateTime.utc(2026),
                  total: 110,
                  currency: 'USD',
                  request: '{"payments":[]}',
                ).toJson(),
              );
        }
        // Keep the timed thank-you screen alive while checking its language.
        // pumpAndSettle would run its countdown all the way to dismissal.
        await tester.pump(const Duration(milliseconds: 400));
        for (final code in ['km', 'en']) {
          await tester.runAsync(() async {
            await tester.tap(find.byType(LanguageButton));
            await Future<void>.delayed(const Duration(milliseconds: 50));
          });
          await tester.pump(const Duration(milliseconds: 400));
          // Get completes locale reassembly after the frame; allow the button's
          // async save to re-enable before attempting the opposite language.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 400));
          expect(display.snapshot['mode'], mode);
          expect(display.snapshot['language'], code);
          expect(platform.states.last['language'], code);
          expect(
            find.text(customerDisplayText(display.snapshot, label)),
            findsOneWidget,
          );
          if (mode != 'idle') {
            expect(
              display.snapshot['lines'][0]['name'],
              code == 'km' ? 'កាហ្វេ' : 'Coffee',
            );
            expect(
              display.snapshot['lines'][0]['details'],
              code == 'km' ? 'ធំ · ទឹកដោះគោ' : 'Large · Milk',
            );
          }
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
    });

    test('an explicitly fixed customer language stays fixed', () async {
      register
              .snapshot
              .value!['context']['profile']['config']['customer_display']['language'] =
          'en';
      register.snapshot.refresh();
      await const AppLanguage().save(const Locale('km'));
      expect(display.snapshot['language'], 'en');
    });

    testWidgets(
      'cart, QR selection, cancellation, committed success and timeout',
      (tester) async {
        expect(display.snapshot['mode'], 'idle');
        register.sales.cart.add(const CartLine(fixture.coffee));
        expect(display.snapshot['mode'], 'order');
        expect(display.snapshot['total'], 110);
        register.sales.customerDisplayPayment.value = (
          id: 'aba',
          name: 'ABA',
          kind: 'qr',
          currency: 'USD',
          amount: 110,
        );
        expect(display.snapshot['mode'], 'payment');
        register.sales.customerDisplayPayment.value = null;
        expect(display.snapshot['mode'], 'order');
        final sale = LocalSale(
          id: 'paid',
          profileId: fixture.profileId,
          operatorId: 'owner',
          createdAt: DateTime.utc(2026),
          total: 110,
          currency: 'USD',
          request: '{"payments":[{"currency":"USD","amount_minor":200},{"currency":"USD","amount_minor":90,"entry_type":"change"}]}',
        );
        register.sales.customerDisplayCompleted.value =
            CustomerCheckoutCompleted(sale.toJson());
        register.sales.clearCart();
        expect(display.snapshot['mode'], 'success');
        expect(display.snapshot['success']['change'], {'USD': 90});
        await tester.pump(const Duration(seconds: 5));
        expect(display.snapshot['mode'], 'success');
        await tester.pump(const Duration(seconds: 1));
        expect(display.snapshot['mode'], 'idle');
      },
    );

    testWidgets('a new order interrupts success; locking clears public state', (
      tester,
    ) async {
      register.sales.cart.add(const CartLine(fixture.coffee));
      final sale = LocalSale(
        id: 'paid',
        profileId: fixture.profileId,
        operatorId: 'owner',
        createdAt: DateTime.utc(2026),
        total: 110,
        currency: 'USD',
        request: '{"payments":[]}',
      );
      register.sales.customerDisplayCompleted.value = CustomerCheckoutCompleted(
        sale.toJson(),
      );
      register.sales.clearCart();
      expect(display.snapshot['mode'], 'success');
      register.sales.cart.add(const CartLine(fixture.coffee, quantity: 2));
      expect(display.snapshot['mode'], 'order');
      register.stage.value = RegisterStage.locked;
      expect(display.snapshot.keys, ['mode']);
      await tester.pump(const Duration(seconds: 7));
      expect(display.snapshot['mode'], 'idle');
    });

    test(
      'confirmed payment includes tips and authoritative currency rounding',
      () {
        final sale = LocalSale(
          id: 'tip-paid',
          profileId: fixture.profileId,
          operatorId: 'owner',
          createdAt: DateTime.utc(2026),
          total: 110,
          currency: 'USD',
          request: '{"tip_minor":15,"currency_rounding_minor":0,"payments":[]}',
          settlement: '{"currency_rounding_minor":-1}',
        );
        register.sales.customerDisplayCompleted.value =
            CustomerCheckoutCompleted(sale.toJson());
        expect(display.snapshot['success']['total'], 124);
      },
    );

    test('portion and modifier labels use the same localized catalog labels as the cart', () {
      register.sales.cart.add(
        const CartLine(
          fixture.coffee,
          portion: {'id': 'large', 'label_en': 'Large', 'price_minor': 100},
          modifiers: [
            {'id': 'milk', 'label': 'Oat milk', 'price_minor': 20},
          ],
          discount: 10,
        ),
      );
      expect(display.snapshot['lines'][0]['details'], 'Large · Oat milk');
      expect(display.snapshot['total'], 121);
      expect(display.snapshot['discount'], 10);
    });

    test('auto-launch, disconnect/reconnect and manual-close suppression', () async {
      final state = register.snapshot.value!;
      state['context']['profile']['config']['customer_display']['auto_launch'] =
          true;
      register.snapshot.refresh();
      platform.attached = [const CustomerScreen('2', 'Customer')];
      await display.refreshScreens();
      await Future<void>.delayed(Duration.zero);
      expect(platform.opened, ['2']);
      platform.attached = [];
      await display.refreshScreens();
      expect(display.active.value, isFalse);
      platform.attached = [const CustomerScreen('2', 'Customer')];
      await display.refreshScreens();
      await Future<void>.delayed(Duration.zero);
      expect(platform.opened, ['2', '2']);
      await display.close();
      await display.refreshScreens();
      expect(platform.opened, hasLength(2));
    });
  });

  test(
    'downloaded media is reusable offline and isolated by business',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'customer-display-test-',
      );
      var downloads = 0;
      var offline = false;
      final cache = CustomerDisplayMedia(
        directory: () async => directory,
        client: MockClient((request) async {
          downloads++;
          if (offline) throw http.ClientException('offline');
          return http.Response.bytes(
            [137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 0, 1, 2],
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );
      try {
        final origin = Uri.parse('https://example.test');
        final file = await cache.resolve('business-one', origin, '/promo.png');
        offline = true;
        expect(await cache.resolve('business-one', origin, '/promo.png'), file);
        expect(downloads, 1);
        await expectLater(
          cache.resolve('business-two', origin, '/promo.png'),
          throwsA(isA<http.ClientException>()),
        );
        await expectLater(
          cache.resolve('business-one', origin, 'file:///private'),
          throwsFormatException,
        );
      } finally {
        cache.dispose();
        await directory.delete(recursive: true);
      }
    },
  );

  final demo = <String, dynamic>{
    'business': 'The Garden Café',
    'language': 'en',
    'currency': 'USD',
    'settings': const CustomerDisplaySettings(enabled: true).toJson(),
    'lines': List.generate(
      24,
      (i) => {
        'name': 'Signature coffee with a long product name $i',
        'quantity': 2,
        'details': 'Large · Oat milk',
        'total': 800,
      },
    ),
    'subtotal': 800,
    'tax': 80,
    'discount': 0,
    'total': 880,
    'payment': {'name': 'ABA Bank', 'currency': 'USD', 'amount': 880},
    'success': {
      'total': 880,
      'currency': 'USD',
      'received': {'USD': 1000},
      'change': {'USD': 120},
    },
  };
  testWidgets('compact Khmer orders support larger customer text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Battambang'),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(480, 320),
            textScaler: TextScaler.linear(1.4),
          ),
          child: Scaffold(
            body: CustomerDisplayView(
              data: {
                ...demo,
                'language': 'km',
                'mode': 'order',
                'lines': [
                  {
                    'name': 'កាហ្វេទឹកដោះគោ រសជាតិពិសេសសម្រាប់អតិថិជន',
                    'quantity': 2,
                    'details': 'ទំហំធំ',
                    'total': 800,
                  },
                ],
              },
              preview: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
  for (final size in [
    const Size(480, 320),
    const Size(600, 960),
    const Size(1366, 768),
  ]) {
    for (final mode in ['idle', 'order', 'payment', 'success']) {
      testWidgets('$mode has no overflow at $size', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'DisplayPreview'),
            home: Scaffold(
              body: RepaintBoundary(
                key: const ValueKey('capture-display'),
                child: CustomerDisplayView(
                  data: {...demo, 'mode': mode},
                  preview: true,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        if (const bool.fromEnvironment('CUSTOMER_DISPLAY_CAPTURE') &&
            size.width != 600) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture-display')),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final folder = await Directory('build/customer-display-preview')
                .create(recursive: true);
            await File('${folder.path}/$mode-${size.width.toInt()}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
        if (mode == 'order') {
          expect(find.text('Total'), findsOneWidget);
          expect(
            find.text(customerDisplayText(demo, 'welcome')),
            size.width >= 1100 ? findsOneWidget : findsNothing,
          );
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
