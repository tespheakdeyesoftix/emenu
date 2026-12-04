import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/qr_sell_view.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_footer.dart';
import 'package:emenu_pos/features/sales/sale/widgets/payment_dialog.dart';
import 'package:emenu_pos/features/sales/sale/widgets/product_options_dialog.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/shared/app_theme.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:timezone/data/latest_all.dart' as timezones;

import 'payment_profile_test.dart' as payments;
import 'register_authority_test.dart' as fixture;

class _Camera extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture?>.broadcast(sync: true);
  int starts = 0, stops = 0, disposals = 0;
  bool denied = false;
  StartOptions? options;

  @override
  Stream<BarcodeCapture?> get barcodesStream => captures.stream;
  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();
  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();
  @override
  Widget buildCameraView() => const ColoredBox(color: Colors.black);
  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async {
    starts++;
    this.options = options;
    if (denied) {
      throw const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      );
    }
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.unavailable,
      size: Size(640, 480),
      numberOfCameras: 1,
    );
  }

  @override
  Future<void> stop() async {
    stops++;
  }

  @override
  Future<void> dispose() async {
    disposals++;
  }

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  void scan(String code) =>
      captures.add(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));
}

void main() {
  timezones.initializeTimeZones();
  late RegisterDatabase database;
  late RegisterController register;
  late MobileScannerPlatform originalCamera;
  late _Camera camera;
  final previewKey = GlobalKey();
  const savePreviews = bool.fromEnvironment('QR_SELL_PREVIEWS');

  setUpAll(() async {
    if (!savePreviews) return;
    final font = FontLoader('Noto Sans Khmer')
      ..addFont(rootBundle.load('assets/fonts/NotoSansKhmer.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  Future<void> preview(WidgetTester tester, String name) async {
    if (!savePreviews) return;
    await tester.runAsync(() async {
      final boundary =
          previewKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('build/qr-sell-previews/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  setUp(() async {
    database = RegisterDatabase(NativeDatabase.memory());
    await fixture.prepare(database);
    final data = payments.snapshot(payments.methods);
    data['context']['profile']['config']['table_mode'] = 'optional';
    data['catalog']['products'] = [
      {...fixture.coffee, 'code': '000123'},
      {'id': 'tea', 'name': 'Tea', 'code': 'TEA', 'price_minor': 200},
      {
        'id': 'soup',
        'name': 'Soup',
        'code': 'SOUP',
        'price_minor': 300,
        'portions': [
          {'id': 'small', 'name': 'Small', 'price_minor': 300},
          {'id': 'large', 'name': 'Large', 'price_minor': 500},
        ],
      },
    ];
    register = RegisterController(database)
      ..snapshot.value = data
      ..installation.value = await database.installation()
      ..operator.value = await database.operatorById('owner');
    originalCamera = MobileScannerPlatform.instance;
    camera = _Camera();
    MobileScannerPlatform.instance = camera;
  });

  tearDown(() async {
    Get.reset();
    MobileScannerPlatform.instance = originalCamera;
    await camera.captures.close();
    await database.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    TargetPlatform platform = TargetPlatform.android,
    Size size = const Size(390, 844),
    Locale locale = const Locale('en'),
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light.copyWith(platform: platform),
        locale: locale,
        translations: PosTranslations(),
        supportedLocales: const [Locale('en'), Locale('km')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: RepaintBoundary(key: previewKey, child: child!),
        ),
        home: RegisterShell(register),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openScanner(WidgetTester tester) async {
    await tester.tap(find.byTooltip('qr_sell'.tr));
    await tester.pumpAndSettle();
    expect(find.byType(QrSellView), findsOneWidget);
  }

  Future<void> closeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await register.sales.flushCart();
  }

  testWidgets(
    'mobile scanner adds exact codes, suppresses duplicates, and retains the cart on back',
    (tester) async {
      await mount(tester);
      Get.find<SaleController>().favoritesOnly.value = true;
      await openScanner(tester);
      expect(camera.options?.cameraDirection, CameraFacing.back);
      expect(camera.options?.cameraLensType, CameraLensType.normal);
      final cameraRect = tester.getRect(
        find.byKey(const ValueKey('qr-sell-camera')),
      );
      expect(cameraRect.height, closeTo((844 - kToolbarHeight) * .35, .1));
      camera.scan('000123');
      camera.scan('000123');
      await tester.pumpAndSettle();
      expect(register.sales.cart.single.quantity, 1);
      camera.scan('missing');
      await tester.pumpAndSettle();
      expect(find.text('Product code not found: missing'), findsOneWidget);
      expect(register.sales.cart, hasLength(1));
      camera.scan('TEA');
      await tester.pumpAndSettle();
      camera.scan('000123');
      await tester.pumpAndSettle();
      expect(register.sales.cart.first.quantity, 2);
      expect(register.sales.cart, hasLength(2));
      expect(
        tester.getRect(find.byType(CartFooter)).bottom,
        lessThanOrEqualTo(844),
      );
      await preview(tester, 'order');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(QrSellView), findsNothing);
      expect(register.sales.cart, hasLength(2));
      expect(camera.disposals, 1);
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    },
  );

  testWidgets('camera pauses for product options, payment, and backgrounding', (
    tester,
  ) async {
    await mount(tester);
    await openScanner(tester);
    camera.scan('SOUP');
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.byType(ProductOptionsDialog),
        matching: find.byType(BottomSheet),
      ),
      findsOneWidget,
    );
    expect(camera.stops, greaterThanOrEqualTo(1));
    camera.scan('TEA');
    expect(register.sales.cart, isEmpty);
    await tester.tap(find.textContaining('Large'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(register.sales.cart.single.portion?['id'], 'large');
    expect(camera.starts, 2);
    await tester.tap(find.widgetWithText(FilledButton, 'Pay'));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentDialog), findsOneWidget);
    expect(camera.stops, 2);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(camera.starts, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pumpAndSettle();
    expect(camera.stops, 3);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(camera.starts, 4);
    expect(tester.takeException(), isNull);
    await closeApp(tester);
  });

  testWidgets(
    'camera denial leaves order actions accessible on a small Khmer screen',
    (tester) async {
      camera.denied = true;
      await mount(
        tester,
        size: const Size(360, 640),
        locale: const Locale('km'),
        textScale: 1.2,
      );
      await openScanner(tester);
      expect(find.text('qr_sell_camera_permission'.tr), findsOneWidget);
      expect(find.byType(CartFooter), findsOneWidget);
      expect(
        tester.getRect(find.byType(CartFooter)).bottom,
        lessThanOrEqualTo(640),
      );
      await preview(tester, 'small-khmer');
      expect(tester.takeException(), isNull);
      await closeApp(tester);
    },
  );

  testWidgets('Windows does not offer an unsupported camera shortcut', (
    tester,
  ) async {
    await mount(tester, platform: TargetPlatform.windows);
    expect(find.byTooltip('QR Sell'), findsNothing);
    expect(camera.starts, 0);
    await closeApp(tester);
  });
}
