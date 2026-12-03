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
  const address = '00:11:22:33:AA:BB';
  const row = {
    'name': 'Receipt printer',
    'transport': 'bluetooth',
    'host': address,
    'escPos': true,
    'description': 'Bluetooth · $address',
  };
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, null);
    Get.reset();
  });

  test('shared Bluetooth aliases serialize writes and a short write leaves the next job runnable', () async {
    const food = ReceiptPrinterSettings(name: 'Food', transport: 'bluetooth', host: address);
    const drink = ReceiptPrinterSettings(name: 'Drink', transport: 'bluetooth', host: address);
    final entered = Completer<void>();
    final release = Completer<void>();
    var writes = 0;
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (call) async {
      final length = (call.arguments['bytes'] as Uint8List).length;
      if (++writes == 1) {
        entered.complete();
        await release.future;
        return length - 1;
      }
      return length;
    });
    final first = expectLater(WindowsReceiptPrinter().printTest(food), throwsFormatException);
    await entered.future;
    final second = WindowsReceiptPrinter().printTest(drink);
    await Future<void>.delayed(Duration.zero);
    expect(writes, 1);
    release.complete();
    await first;
    await second;
    expect(writes, 2);
  });

  testWidgets(
    'Android shows Bluetooth, handles access errors, pairs and saves the address',
    (tester) async {
      String? failure;
      var openedSettings = false;
      final testJobs = <MethodCall>[];
      messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
        call,
      ) async {
        switch (call.method) {
          case 'devices':
          case 'printers':
            return [];
          case 'bluetoothPrinters':
            if (failure != null) throw PlatformException(code: failure);
            return {
              'endpoints': [row],
              'nearby': [],
            };
          case 'bluetoothSettings':
            openedSettings = true;
            return true;
          case 'bluetoothPrint':
            testJobs.add(call);
            return (call.arguments['bytes'] as Uint8List).length;
        }
        throw MissingPluginException();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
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
      expect(find.text('Find Bluetooth printers'), findsOneWidget);
      expect(find.text('Refresh Windows devices'), findsNothing);
      for (final code in [
        'printer_bluetooth_permission',
        'printer_bluetooth_off',
        'printer_bluetooth_unavailable',
      ]) {
        failure = code;
        await tester.tap(find.text('Find Bluetooth printers'));
        await tester.pumpAndSettle();
        expect(find.text(code.tr), findsOneWidget);
      }
      failure = null;
      await tester.tap(find.text('Find Bluetooth printers'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Bluetooth settings'));
      await tester.pumpAndSettle();
      expect(openedSettings, isTrue);
      await tester.ensureVisible(find.text('Receipt printer'));
      await tester.tap(find.byTooltip('Test print'));
      await tester.pumpAndSettle();
      expect(testJobs.single.arguments['address'], address);
      expect(testJobs.single.arguments['bytes'], [
        0x1b, 0x40, ...'ePOS printer test'.codeUnits, 0x0a, 0x1b, 0x64, 2,
      ]);
      expect(find.text('Test print sent to Receipt printer.'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await tester.pumpAndSettle();
      expect(find.text('Save (0)'), findsOneWidget);
      await tester.tap(find.text('Receipt printer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save (1)'));
      await tester.pumpAndSettle();
      final printer = ReceiptPrinterSettings.fromJson(saved!.single.toJson());
      expect(printer.host, address);
      expect(printer.transport, 'bluetooth');
      expect(printer.raw, isTrue);
      expect(printer.identity, 'bluetooth:${address.toLowerCase()}');
    },
  );

  test(
    'Bluetooth receipts send raster ESC/POS bytes to the selected address',
    () async {
      MethodCall? job;
      messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
        call,
      ) async {
        job = call;
        return (call.arguments['bytes'] as Uint8List).length;
      });
      final settings = DiscoveredPrinter.fromNative(row).settings;
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(
        const ui.Rect.fromLTWH(0, 0, 128, 1),
        ui.Paint()..color = const ui.Color(0xff000000),
      );
      final raster = RenderedReceipt(recorder.endRecording(), 128, 1, []);
      addTearDown(raster.dispose);
      final printer = WindowsReceiptPrinter();
      final geometry = await printer.geometry(settings, 80);
      final expected = encodeEscPos(
        await raster.bands(rows: 256).toList(),
        copies: 2,
      );
      await printer.send(
        settings,
        raster,
        paperMm: 80,
        geometry: geometry,
        copies: 2,
        title: 'Test',
      );
      expect(job!.method, 'bluetoothPrint');
      expect(job!.arguments['address'], address);
      expect(job!.arguments['bytes'], expected);
      final another = DiscoveredPrinter.fromNative({
        ...row,
        'host': '00:11:22:33:AA:CC',
      }).settings;
      expect(another.identity, isNot(settings.identity));
    },
  );
}
