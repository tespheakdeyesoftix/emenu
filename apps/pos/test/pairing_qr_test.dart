import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:emenu_pos/core/store_transport.dart';
import 'package:emenu_pos/auths/login_controller.dart';
import 'package:emenu_pos/auths/login_screen.dart';
import 'package:emenu_pos/auths/login_service.dart';
import 'package:emenu_pos/auths/widgets/pair_from_login_dialog.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/ui/pairing_qr_card.dart';
import 'package:emenu_pos/ui/pairing_scan_dialog.dart';
import 'package:emenu_pos/ui/store_device_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'support/receipt_register_fixture.dart';

class PairingCamera extends MobileScannerPlatform {
  final captures = StreamController<BarcodeCapture?>.broadcast(sync: true);
  bool denied = false;
  int disposals = 0;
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
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {
    disposals++;
  }

  @override
  Future<void> updateScanWindow(Rect? window) async {}
  void scan(String value) => captures.add(
    BarcodeCapture(
      barcodes: [Barcode(rawValue: value, format: BarcodeFormat.qrCode)],
    ),
  );
}

class PairRegister extends RegisterController {
  PairRegister(super.database);
  final attempts = <(String, String)>[];
  @override
  Future<void> pairStore(String code, String label) async {
    attempts.add((code, label));
  }
}

class SetupPairService extends LoginService {
  SetupPairService(super.register);
  final attempts = <(String, String, String)>[];
  @override
  Future<void> pairFromLogin({
    required String code,
    required String label,
    required String identifier,
    required String password,
  }) async {
    attempts.add((code, label, identifier));
  }
}

void main() {
  late MobileScannerPlatform originalCamera;
  late PairingCamera camera;
  final invite = StoreInvitation(
    StoreEndpoint('https://192.168.1.25:8879', 'a' * 64),
    'b' * 43,
  );
  setUp(() {
    originalCamera = MobileScannerPlatform.instance;
    camera = PairingCamera();
    MobileScannerPlatform.instance = camera;
  });
  tearDown(() async {
    MobileScannerPlatform.instance = originalCamera;
    await camera.captures.close();
    Get.reset();
  });

  Future<PairRegister> register() async {
    final fixture = await ReceiptTestRegister.create((_, _, _) async {});
    addTearDown(fixture.database.close);
    return PairRegister(fixture.database)
      ..installation.value = fixture.installation.value
      ..operator.value = fixture.operator.value
      ..snapshot.value = fixture.snapshot.value;
  }

  Widget app(
    Widget child, {
    TargetPlatform platform = TargetPlatform.android,
    String locale = 'en',
  }) => GetMaterialApp(
    theme: ThemeData(platform: platform),
    locale: Locale(locale),
    translations: PosTranslations(),
    home: Scaffold(body: child),
  );

  testWidgets('fresh login opens pairing before a business is selected', (
    tester,
  ) async {
    final controller = await register();
    controller.installation.value = null;
    controller.operator.value = null;
    controller.stage.value = RegisterStage.activation;
    final service = SetupPairService(controller);
    Get.put<LoginController>(LoginController(service));
    await tester.pumpWidget(app(const LoginScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Pair with main POS'), findsOneWidget);
    await tester.ensureVisible(find.text('Pair with main POS'));
    await tester.tap(find.text('Pair with main POS'));
    await tester.pumpAndSettle();
    expect(find.byType(PairFromLoginDialog), findsOneWidget);
    expect(find.text('Find nearby servers'), findsOneWidget);
    await tester.tap(find.text('Scan pairing QR'));
    await tester.pumpAndSettle();
    final setupInvite = StoreInvitation(
      invite.endpoint,
      invite.secret,
      setup: const StorePairingSetup(
        businessId: 'business-123',
        businessSlug: 'my-shop',
        branchId: 'branch',
        profileId: 'profile',
      ),
    );
    camera.scan(setupInvite.encode());
    await tester.pumpAndSettle();
    expect(find.textContaining('Business ID: business-123'), findsOneWidget);
    expect(service.attempts, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('setup-pairing-name')),
      'Waiter phone',
    );
    await tester.enterText(
      find.byKey(const ValueKey('setup-pairing-account')),
      'owner@example.test',
    );
    await tester.enterText(
      find.byKey(const ValueKey('setup-pairing-password')),
      'secret',
    );
    await tester.ensureVisible(find.text('Pair this till'));
    await tester.tap(find.text('Pair this till'));
    await tester.pumpAndSettle();
    expect(service.attempts, [
      (setupInvite.encode(), 'Waiter phone', 'owner@example.test'),
    ]);
    expect(find.byType(PairFromLoginDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'first-open Windows pairing supports paste and explains legacy QR',
    (tester) async {
      final controller = await register();
      controller.installation.value = null;
      final service = SetupPairService(controller);
      await tester.pumpWidget(
        app(
          PairFromLoginDialog(service: service),
          platform: TargetPlatform.windows,
        ),
      );
      expect(find.text('Scan pairing QR'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('setup-pairing-code')),
        invite.encode(),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('generate a new QR'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Pair this till'),
            )
            .onPressed,
        isNull,
      );
      expect(service.attempts, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('QR retains the complete pinned invitation and hides after use', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    var available = true;
    final boundary = GlobalKey();
    await tester.pumpWidget(
      app(
        Center(
          child: SizedBox(
            width: 360,
            child: RepaintBoundary(
              key: boundary,
              child: PairingQrCard(
                invitation: invite,
                expiresAt: DateTime.now().add(const Duration(minutes: 5)),
                isAvailable: () => available,
              ),
            ),
          ),
        ),
      ),
    );
    final qr =
        tester
                .widget<CustomPaint>(find.byKey(const ValueKey('pairing-qr')))
                .painter!
            as PairingQrPainter;
    expect(
      StoreInvitation.parse(qr.code).endpoint.fingerprint,
      invite.endpoint.fingerprint,
    );
    expect(StoreInvitation.parse(qr.code).secret, invite.secret);
    await tester.tap(find.text('Copy code'));
    await tester.pump();
    expect(copied, invite.encode());
    // A screenshot is available for visual inspection without including real credentials.
    await tester.runAsync(() async {
      final image =
          await (boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/pairing-qr-preview.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
    available = false;
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('pairing-qr')), findsNothing);
    expect(find.text('Copy code'), findsNothing);
    expect(find.textContaining('used or expired'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('expired invitation never shows a QR or copy action', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        PairingQrCard(
          invitation: invite,
          expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
          isAvailable: () => true,
        ),
      ),
    );
    expect(find.byKey(const ValueKey('pairing-qr')), findsNothing);
    expect(find.text('Copy code'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'scan validates QR, ignores repeats, and requires explicit pair with a till name',
    (tester) async {
      final controller = await register();
      await tester.pumpWidget(app(StoreDeviceDialog.client(controller)));
      expect(find.text('Find nearby servers'), findsOneWidget);
      await tester.tap(find.text('Scan pairing QR'));
      await tester.pumpAndSettle();
      expect(camera.options?.formats, [BarcodeFormat.qrCode]);
      camera.scan('https://unrelated.example/qr');
      await tester.pumpAndSettle();
      expect(find.text('Invalid pairing code'), findsOneWidget);
      camera.scan(invite.encode());
      camera.scan(invite.encode());
      await tester.pumpAndSettle();
      expect(find.byType(PairingScanDialog), findsNothing);
      expect(camera.disposals, 1);
      expect(find.textContaining('192.168.1.25'), findsOneWidget);
      expect(controller.attempts, isEmpty);
      await tester.ensureVisible(find.text('Pair this till'));
      await tester.tap(find.text('Pair this till'));
      await tester.pump();
      expect(controller.attempts, isEmpty);
      expect(controller.message.value, 'TILL_NAME_REQUIRED');
      await tester.enterText(
        find.byKey(const ValueKey('pairing-till-name')),
        'Waiter phone',
      );
      await tester.ensureVisible(find.text('Pair this till'));
      await tester.tap(find.text('Pair this till'));
      await tester.pumpAndSettle();
      expect(controller.attempts, [(invite.encode(), 'Waiter phone')]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('denied camera can return to paste a code', (tester) async {
    camera.denied = true;
    final controller = await register();
    await tester.pumpWidget(app(StoreDeviceDialog.client(controller)));
    await tester.tap(find.text('Scan pairing QR'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Allow camera access'), findsOneWidget);
    await tester.tap(find.text('Enter or paste a code instead'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('pairing-code')), findsOneWidget);
    expect(controller.attempts, isEmpty);
  });

  testWidgets(
    'Windows keeps USB scanner and paste entry without starting a camera',
    (tester) async {
      final controller = await register();
      await tester.pumpWidget(
        app(
          StoreDeviceDialog.client(controller),
          platform: TargetPlatform.windows,
        ),
      );
      expect(find.text('Scan pairing QR'), findsNothing);
      expect(find.textContaining('2D USB scanner'), findsOneWidget);
      expect(camera.options, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('pairing-till-name')),
        'Counter 2',
      );
      await tester.enterText(
        find.byKey(const ValueKey('pairing-code')),
        invite.encode(),
      );
      await tester.ensureVisible(find.text('Pair this till'));
      await tester.tap(find.text('Pair this till'));
      await tester.pump();
      expect(controller.attempts, [(invite.encode(), 'Counter 2')]);
    },
  );

  testWidgets(
    'switching operator while scanning cannot use the previous owner dialog',
    (tester) async {
      final controller = await register();
      await tester.pumpWidget(app(StoreDeviceDialog.client(controller)));
      await tester.tap(find.text('Scan pairing QR'));
      await tester.pumpAndSettle();
      controller.operator.value = null;
      camera.scan(invite.encode());
      await tester.pumpAndSettle();
      expect(find.byType(PairingScanDialog), findsNothing);
      expect(find.byKey(const ValueKey('pairing-code')), findsNothing);
      expect(controller.attempts, isEmpty);
      expect(find.textContaining('owner', findRichText: true), findsWidgets);
    },
  );

  for (final locale in ['en', 'km']) {
    testWidgets('first-open dialog fits mobile in $locale with large text', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = await register();
      controller.installation.value = null;
      await tester.pumpWidget(app(MediaQuery(
        data: const MediaQueryData(size: Size(390, 700), textScaler: TextScaler.linear(1.4)),
        child: PairFromLoginDialog(service: SetupPairService(controller))), locale: locale));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('store device dialogs fit mobile in $locale with large text', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = await register();
      for (final dialog in [
        StoreDeviceDialog.server(controller),
        StoreDeviceDialog.client(controller),
      ]) {
        await tester.pumpWidget(
          app(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(390, 844),
                textScaler: TextScaler.linear(1.4),
              ),
              child: KeyedSubtree(key: ObjectKey(dialog), child: dialog),
            ),
            locale: locale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  }
}
