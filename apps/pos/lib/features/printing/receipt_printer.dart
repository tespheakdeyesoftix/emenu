import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../core/pos_api.dart';
import 'receipt_renderer.dart';

class ReceiptPrinterSettings {
  const ReceiptPrinterSettings({
    required this.name,
    this.escPos = false,
    this.dpi = 203,
    this.widthDots = 576,
    this.leftMarginDots = 0,
    this.bandRows = 256,
  });
  final String name;
  final bool escPos;
  final int dpi, widthDots, leftMarginDots, bandRows;
  Json toJson() => {
    'name': name,
    'escPos': escPos,
    'dpi': dpi,
    'widthDots': widthDots,
    'leftMarginDots': leftMarginDots,
    'bandRows': bandRows,
  };
  factory ReceiptPrinterSettings.fromJson(Json data) => ReceiptPrinterSettings(
    name: data['name'] as String,
    escPos: data['escPos'] == true,
    dpi: data['dpi'] as int? ?? 203,
    widthDots: data['widthDots'] as int? ?? 576,
    leftMarginDots: data['leftMarginDots'] as int? ?? 0,
    bandRows: data['bandRows'] as int? ?? 256,
  );
}

abstract interface class ReceiptPrinter {
  Future<List<String>> printers();
  Future<PrinterGeometry> geometry(
    ReceiptPrinterSettings settings,
    int paperMm,
  );
  Future<void> send(
    ReceiptPrinterSettings settings,
    RenderedReceipt raster, {
    required int paperMm,
    required int dpi,
    required int copies,
    required String title,
    String? outputPath,
  });
}

class WindowsReceiptPrinter implements ReceiptPrinter {
  static const channel = MethodChannel('emenu/receipt_printer');
  @override
  Future<List<String>> printers() async =>
      (await channel.invokeListMethod<String>('printers')) ?? [];
  @override
  Future<PrinterGeometry> geometry(
    ReceiptPrinterSettings settings,
    int paperMm,
  ) async {
    if (settings.escPos) {
      return PrinterGeometry(
        dpi: settings.dpi,
        widthDots: (paperMm * settings.dpi / 25.4).floor().clamp(
          0,
          settings.widthDots,
        ),
        leftMarginDots: settings.leftMarginDots,
      );
    }
    final caps = await channel.invokeMapMethod<String, dynamic>('geometry', {
      'name': settings.name,
      'paperMm': paperMm,
    });
    return PrinterGeometry(
      dpi: caps!['dpi'] as int,
      widthDots: caps['widthDots'] as int,
      leftMarginDots: settings.leftMarginDots,
    );
  }

  @override
  Future<void> send(
    ReceiptPrinterSettings settings,
    RenderedReceipt raster, {
    required int paperMm,
    required int dpi,
    required int copies,
    required String title,
    String? outputPath,
  }) async {
    if (copies < 1 || copies > 10) {
      throw const FormatException('receipt_invalid_copies');
    }
    final bands = await raster.bands(rows: settings.bandRows).toList();
    if (settings.escPos) {
      await channel.invokeMethod<int>('raw', {
        'name': settings.name,
        'title': title,
        'bytes': encodeEscPos(bands, copies: copies),
      });
    } else {
      await channel.invokeMethod<int>('raster', {
        'name': settings.name,
        'title': title,
        'paperMm': paperMm,
        'dpi': dpi,
        'width': raster.width,
        'height': raster.height,
        'copies': copies,
        'outputPath': ?outputPath,
        'bands': [
          for (final band in bands)
            {'top': band.top, 'height': band.height, 'rgba': band.rgba},
        ],
      });
    }
  }
}

/// Copies are emitted here only for RAW jobs. The printer driver receives one job.
Uint8List encodeEscPos(List<ReceiptRasterBand> bands, {required int copies}) {
  if (copies < 1 || copies > 10 || bands.isEmpty) {
    throw ArgumentError('Invalid raster job');
  }
  final output = BytesBuilder(copy: false);
  for (var copy = 0; copy < copies; copy++) {
    output.add([0x1b, 0x40, 0x1b, 0x61, 0]);
    var top = 0;
    for (final band in bands) {
      if (band.top != top ||
          band.height < 1 ||
          band.height > 4096 ||
          band.rgba.length != band.width * band.height * 4) {
        throw ArgumentError('Non-contiguous raster bands');
      }
      top += band.height;
      final rowBytes = (band.width + 7) ~/ 8;
      output.add([
        0x1d,
        0x76,
        0x30,
        0,
        rowBytes & 255,
        rowBytes >> 8,
        band.height & 255,
        band.height >> 8,
      ]);
      final pixels = Uint8List(rowBytes * band.height);
      for (var y = 0; y < band.height; y++) {
        for (var x = 0; x < band.width; x++) {
          final p = (y * band.width + x) * 4;
          final luminance =
              (band.rgba[p] * 299 +
                  band.rgba[p + 1] * 587 +
                  band.rgba[p + 2] * 114) ~/
              1000;
          if (luminance < 160 && band.rgba[p + 3] > 127) {
            pixels[y * rowBytes + x ~/ 8] |= 128 >> (x % 8);
          }
        }
      }
      output.add(pixels);
    }
    output.add([0x1b, 0x64, 3, 0x1d, 0x56, 1]);
  }
  return output.takeBytes();
}
