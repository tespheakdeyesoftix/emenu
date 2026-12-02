import 'dart:async';
import 'dart:ui' as ui;

import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/settings/printer_discovery.dart';
import 'package:emenu_pos/features/settings/widgets/discover_printer_dialog_widget.dart';
import 'package:emenu_pos/shared/detail_dialog.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

class _Discovery extends PrinterDiscovery {
  @override
  Future<List<String>> localRanges() async => [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const row = {
    'name': 'SUNMI Built-in Printer',
    'transport': 'sunmi',
    'escPos': true,
    'dpi': 203,
    'widthDots': 576,
    'description': 'SUNMI T2 · Built-in thermal printer',
  };
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, null);
    Get.reset();
  });

  testWidgets(
    'Android discovers and assigns the built-in SUNMI without Bluetooth',
    (tester) async {
      messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
        call,
      ) async {
        expect(call.method, 'devices');
        return [row];
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 768);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      List<ReceiptPrinterSettings>? saved;
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  saved =
                      await showResponsiveDialog<List<ReceiptPrinterSettings>>(
                        context: context,
                        builder: (_) => DiscoverPrinterDialogWidget(
                          discovery: _Discovery(),
                        ),
                      );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('SUNMI Built-in Printer'), findsOneWidget);
      expect(find.text('Refresh Windows devices'), findsNothing);
      await tester.tap(find.text('SUNMI Built-in Printer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save (1)'));
      await tester.pumpAndSettle();
      final printer = ReceiptPrinterSettings.fromJson(saved!.single.toJson());
      expect(printer.transport, 'sunmi');
      expect(printer.widthDots, 576);
      expect(printer.dpi, 203);
      expect(printer.raw, isTrue);
    },
  );

  test('SUNMI uses actual paper width, sends receipt bytes and waits for confirmation', () async {
    final acknowledgement = Completer<int>();
    MethodCall? job;
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
      call,
    ) async {
      if (call.method == 'sunmiGeometry') return {'dpi': 203, 'widthDots': 384};
      expect(call.method, 'sunmiPrint');
      job = call;
      return acknowledgement.future;
    });
    final settings = DiscoveredPrinter.fromNative(row).settings;
    final printer = WindowsReceiptPrinter();
    final geometry = await printer.geometry(settings, 80);
    expect(geometry.widthDots, 384);
    expect(geometry.dpi, 203);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      const ui.Rect.fromLTWH(0, 0, 384, 1),
      ui.Paint()..color = const ui.Color(0xff000000),
    );
    final raster = RenderedReceipt(recorder.endRecording(), 384, 1, []);
    addTearDown(raster.dispose);
    final expected = encodeEscPos(
      await raster.bands(rows: 256).toList(),
      copies: 2,
    );
    var completed = false;
    final sending = printer
        .send(
          settings,
          raster,
          paperMm: 80,
          geometry: geometry,
          copies: 2,
          title: 'Bill',
        )
        .then((_) => completed = true);
    while (job == null) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    expect(job!.arguments['bytes'], expected);
    expect(completed, isFalse);
    acknowledgement.complete(expected.length);
    await sending;
    expect(completed, isTrue);
  });

  test('missing SUNMI service and paper-out errors propagate', () async {
    var failGeometry = true;
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
      call,
    ) async {
      if (call.method == 'sunmiGeometry') {
        if (failGeometry) {
          throw PlatformException(code: 'printer_sunmi_unavailable');
        }
        return {'dpi': 203, 'widthDots': 576};
      }
      throw PlatformException(code: 'printer_sunmi_paper_out');
    });
    final printer = WindowsReceiptPrinter();
    final settings = DiscoveredPrinter.fromNative(row).settings;
    await expectLater(
      printer.geometry(settings, 80),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          'printer_sunmi_unavailable',
        ),
      ),
    );
    failGeometry = false;
    final geometry = await printer.geometry(settings, 80);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final raster = RenderedReceipt(recorder.endRecording(), 576, 1, []);
    addTearDown(raster.dispose);
    await expectLater(
      printer.send(
        settings,
        raster,
        paperMm: 80,
        geometry: geometry,
        copies: 1,
        title: 'Bill',
      ),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.code,
          'code',
          'printer_sunmi_paper_out',
        ),
      ),
    );
  });
}
