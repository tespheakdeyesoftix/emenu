import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/printing/printer_mapping_store.dart';
import 'package:emenu_pos/features/printing/receipt_printer.dart';
import 'package:emenu_pos/features/printing/receipt_renderer.dart';
import 'package:emenu_pos/features/shifts/shift_report_printing.dart';
import 'package:emenu_pos/features/shifts/thermal_report_paper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
// ignore: implementation_imports
import 'package:printing/src/interface.dart';

const _thermal = ReceiptPrinterSettings(
  name: 'Receipt LAN',
  transport: 'network',
  host: '192.168.1.50',
);

class _Mappings extends PrinterMappingStore {
  String? scopeRead;
  @override
  Future<Map<String, List<ReceiptPrinterSettings>>> read(String scope) async {
    scopeRead = scope;
    return {
      'receipt': [_thermal],
      'duplicate': [_thermal],
      'kitchen': [const ReceiptPrinterSettings(name: 'Kitchen')],
    };
  }
}

class _ThermalPrinter implements ReceiptPrinter {
  final jobs = <String>[];
  bool fail = false;

  @override
  Future<List<String>> printers() async => [];
  @override
  Future<PrinterGeometry> geometry(
    ReceiptPrinterSettings settings,
    int paperMm,
  ) async {
    expect(paperMm, 80);
    return const PrinterGeometry(dpi: 203, widthDots: 384, leftMarginDots: 8);
  }

  @override
  Future<void> send(
    ReceiptPrinterSettings settings,
    RenderedReceipt raster, {
    required int paperMm,
    required PrinterGeometry geometry,
    required int copies,
    required String title,
    String? outputPath,
  }) async {
    expect(settings.identity, _thermal.identity);
    expect(paperMm, 80);
    expect(copies, 1);
    expect(raster.width, 384);
    expect(raster.height, greaterThan(0));
    final bands = await raster.bands(rows: 128).toList();
    expect(
      bands.fold<int>(0, (height, band) => height + band.height),
      raster.height,
    );
    var hasInk = false;
    for (final band in bands) {
      for (var index = 0; index < band.rgba.length; index += 4) {
        if (band.rgba[index] < 128) {
          hasInk = true;
          break;
        }
      }
    }
    expect(hasInk, isTrue);
    jobs.add(title);
    if (fail) throw StateError('Offline');
  }
}

class _SystemPrinter extends PrintingPlatform {
  PdfPageFormat? format;
  Uint8List? bytes;
  String? title;

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
    bool windowsModernDialog,
  ) async {
    this.format = format;
    title = name;
    bytes = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

List<ThermalReportPage> _pages() => ThermalReportPage.paginate([
  const TicketLine.title('Shift Report'),
  for (var index = 0; index < 60; index++) TicketLine('Cash $index', '\$10.00'),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('thermal destinations use this profile and exclude kitchen printers and duplicates', () async {
    final mappings = _Mappings();
    final service = ShiftReportPrinting(mappings: mappings);
    final devices = await service.thermalPrinters(
      const RegisterInstallation(
        id: 1,
        apiOrigin: 'https://pos.example.test',
        businessSlug: 'cafe',
        businessId: 'business',
        branchId: 'branch',
        profileId: 'profile',
      ),
      [
        {'id': 'receipt', 'printer_type': 'Receipt Printer'},
        {'id': 'duplicate', 'printer_type': 'Receipt Printer'},
        {'id': 'kitchen', 'printer_type': 'KOT Printer'},
      ],
    );
    expect(devices.map((device) => device.name), ['Receipt LAN']);
    expect(
      mappings.scopeRead,
      PrinterMappingStore.scope(
        'https://pos.example.test',
        'business',
        'profile',
      ),
    );
  });

  test(
    'thermal reports rasterize every page as one continuous printer job',
    () async {
      final printer = _ThermalPrinter();
      final pages = _pages();
      expect(pages.length, greaterThan(1));
      expect(
        await ShiftReportPrinting(printer: printer)
            .printThermal(pages, 'SH-001', _thermal),
        isTrue,
      );
      expect(printer.jobs, ['SH-001']);
    },
  );

  test('thermal delivery stops after a failed page', () async {
    final printer = _ThermalPrinter()..fail = true;
    await expectLater(
      ShiftReportPrinting(printer: printer)
          .printThermal(_pages(), 'SH-001', _thermal),
      throwsStateError,
    );
    expect(printer.jobs, ['SH-001']);
  });

  for (final transport in ['network', 'bluetooth']) {
    test(
      'simultaneous long reports arrive intact with one cut each over $transport',
      () async {
        final packets = <List<int>>[];
        var port = 9100;
        if (transport == 'network') {
          final socket = await ServerSocket.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          addTearDown(socket.close);
          port = socket.port;
          socket.listen((client) async {
            packets.add(
              await client.fold<List<int>>(
                [],
                (all, chunk) => all..addAll(chunk),
              ),
            );
            await client.close();
          });
        } else {
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(WindowsReceiptPrinter.channel, (
            call,
          ) async {
            expect(call.method, 'bluetoothPrint');
            final bytes = call.arguments['bytes'] as Uint8List;
            packets.add(bytes);
            return bytes.length;
          });
          addTearDown(
            () => messenger.setMockMethodCallHandler(
              WindowsReceiptPrinter.channel,
              null,
            ),
          );
        }
        final service = ShiftReportPrinting();
        final documents = [
          for (final count in [46, 68])
            ThermalReportPage.paginate([
              for (var i = 0; i < count; i++)
                TicketLine('Invoice $i', '$count'),
            ]),
        ];
        Future<bool> send(int index) => service.printThermal(
          documents[index],
          'Report $index',
          ReceiptPrinterSettings(
            name: 'Alias $index',
            transport: transport,
            widthDots: 192,
            port: port,
            host: transport == 'network' ? '127.0.0.1' : '01:23:45:67:89:ab',
          ),
        );
        await send(0);
        await send(1);
        final expected = [...packets];
        expect(expected.length, 2);
        expect(expected[0].length, isNot(expected[1].length));
        packets.clear();
        await Future.wait([send(0), send(1)]);
        expect(packets.length, 2);
        for (final packet in packets) {
          expect(
            packet,
            orderedEquals(
              expected.singleWhere((b) => b.length == packet.length),
            ),
          );
          expect(packet.take(5), [0x1b, 0x40, 0x1b, 0x61, 0]);
          var offset = 5;
          while (packet[offset] == 0x1d && packet[offset + 1] == 0x76) {
            final width = packet[offset + 4] + 256 * packet[offset + 5];
            final rows = packet[offset + 6] + 256 * packet[offset + 7];
            offset += 8 + width * rows;
          }
          expect(packet.skip(offset), [0x1b, 0x64, 3, 0x1d, 0x56, 1]);
        }
        expect(
          documents
              .expand((pages) => pages)
              .expand((page) => page.lines)
              .any(
                (line) => RegExp(r'^\d+ / \d+$').hasMatch(line.amount ?? ''),
              ),
          isFalse,
        );
      },
    );
  }

  test(
    'system printing supplies an A4 PDF to the platform print dialog',
    () async {
      final original = PrintingPlatform.instance;
      final system = _SystemPrinter();
      PrintingPlatform.instance = system;
      addTearDown(() => PrintingPlatform.instance = original);
      expect(
        await ShiftReportPrinting().printSystem(_pages(), 'SH-001'),
        isTrue,
      );
      expect(system.format!.width, PdfPageFormat.a4.width);
      expect(system.format!.height, PdfPageFormat.a4.height);
      expect(system.title, 'SH-001');
      expect(String.fromCharCodes(system.bytes!.take(5)), '%PDF-');
    },
  );
}
