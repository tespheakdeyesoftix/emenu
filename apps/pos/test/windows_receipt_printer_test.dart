import 'dart:io';
import 'dart:ui' as ui;

import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const settings = ReceiptPrinterSettings(name: 'XP-80C (copy 1)');
  const geometry = PrinterGeometry(dpi: 203, widthDots: 576);

  tearDown(() {
    messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, null);
  });

  Future<void> printReceipt() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder);
    final raster = RenderedReceipt(recorder.endRecording(), 576, 1, []);
    try {
      await WindowsReceiptPrinter().send(
        settings,
        raster,
        paperMm: 80,
        geometry: geometry,
        copies: 1,
        title: 'Paid receipt',
      );
    } finally {
      raster.dispose();
    }
  }

  group('Windows driver drawer compatibility', () {
    for (final legacy in [true, false]) {
      test(
        'receipt still prints when drawer method is absent, legacy=$legacy',
        () async {
          final calls = <String>[];
          messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
            call,
          ) async {
            calls.add(call.method);
            if (call.method == 'drawerOption') {
              if (legacy) {
                throw PlatformException(
                  code: 'PRINT_FAILED',
                  message: 'Unsupported print operation',
                );
              }
              throw MissingPluginException();
            }
            expect(call.method, 'raster');
            expect(call.arguments['name'], settings.name);
            expect(call.arguments['copies'], 1);
            return 1;
          });

          await printReceipt();
          expect(calls, ['drawerOption', 'raster']);
          calls.clear();
          expect(
            await WindowsReceiptPrinter().openCashDrawer(settings),
            isFalse,
          );
          expect(calls, ['drawerOption']);
        },
      );
    }

    test(
      'supported driver prints without a pulse and checkout sends only a pulse',
      () async {
        final calls = <MethodCall>[];
        messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
          call,
        ) async {
          calls.add(call);
          if (call.method == 'drawerOption') return 'Option1';
          return 1;
        });

        await printReceipt();
        expect(calls.map((call) => call.method), ['drawerOption', 'raster']);
        calls.clear();
        expect(await WindowsReceiptPrinter().openCashDrawer(settings), isTrue);
        expect(calls.map((call) => call.method), ['drawerOption', 'raw']);
        expect(calls.last.arguments['bytes'], [0x1b, 0x70, 0, 25, 250]);
      },
    );

    test(
      'driver without a drawer still prints without sending a pulse',
      () async {
        final calls = <String>[];
        messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
          call,
        ) async {
          calls.add(call.method);
          return call.method == 'drawerOption' ? '' : 1;
        });

        await printReceipt();
        expect(calls, ['drawerOption', 'raster']);
        calls.clear();
        expect(await WindowsReceiptPrinter().openCashDrawer(settings), isFalse);
        expect(calls, ['drawerOption']);
      },
    );

    test(
      'real driver errors are not hidden by the compatibility fallback',
      () async {
        final calls = <String>[];
        messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
          call,
        ) async {
          calls.add(call.method);
          throw PlatformException(
            code: 'PRINT_FAILED',
            message: 'Cannot read printer drawer settings',
          );
        });

        await expectLater(
          printReceipt(),
          throwsA(
            isA<PlatformException>().having(
              (error) => error.message,
              'message',
              'Cannot read printer drawer settings',
            ),
          ),
        );
        expect(calls, ['drawerOption']);
      },
    );
  }, skip: !Platform.isWindows);
}
