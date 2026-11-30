import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/pos_api.dart';
import 'receipt_renderer.dart';

class ReceiptPrinterSettings {
  const ReceiptPrinterSettings({
    required this.name,
    this.alias,
    this.labelHeightMm,
    this.escPos = false,
    this.dpi = 203,
    this.widthDots = 576,
    this.leftMarginDots = 0,
    this.bandRows = 256,
    this.transport = 'windows',
    this.host,
    this.port = 9100,
    this.baudRate = 9600,
  });
  final String name;
  final int? labelHeightMm;
  final String? alias;
  String get displayName =>
      alias?.trim().isNotEmpty == true ? alias!.trim() : name;
  final bool escPos;
  final int dpi, widthDots, leftMarginDots, bandRows;
  final String transport;
  final String? host;
  final int port, baudRate;
  String get identity => transport == 'network'
      ? 'network:${host?.toLowerCase()}:$port'
      : '$transport:${name.toLowerCase()}';
  // Windows label jobs need the driver's media size and label command language.
  bool get raw => transport != 'windows' || (escPos && labelHeightMm == null);
  ReceiptPrinterSettings withPaperHeight(int? heightMm) =>
      labelHeightMm == heightMm
      ? this
      : ReceiptPrinterSettings.fromJson({
          ...toJson(),
          'labelHeightMm': heightMm,
        });
  Json toJson() => {
    'name': name,
    'labelHeightMm': ?labelHeightMm,
    'alias': ?alias,
    'escPos': escPos,
    'dpi': dpi,
    'widthDots': widthDots,
    'leftMarginDots': leftMarginDots,
    'bandRows': bandRows,
    'transport': transport,
    'host': host,
    'port': port,
    'baudRate': baudRate,
  };
  factory ReceiptPrinterSettings.fromJson(Json data) => ReceiptPrinterSettings(
    name: data['name'] as String,
    labelHeightMm: data['labelHeightMm'] as int?,
    alias: data['alias'] as String?,
    escPos: data['escPos'] == true,
    dpi: data['dpi'] as int? ?? 203,
    widthDots: data['widthDots'] as int? ?? 576,
    leftMarginDots: data['leftMarginDots'] as int? ?? 0,
    bandRows: data['bandRows'] as int? ?? 256,
    transport: data['transport'] as String? ?? 'windows',
    host: data['host'] as String?,
    port: data['port'] as int? ?? 9100,
    baudRate: data['baudRate'] as int? ?? 9600,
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
    required PrinterGeometry geometry,
    required int copies,
    required String title,
    String? outputPath,
  });
}

/// Binds media, layout geometry and spool settings for one ticket destination.
class TicketPrintTarget {
  TicketPrintTarget._(this.printer, this.device, this.widthMm, this.geometry);
  final ReceiptPrinter printer;
  final ReceiptPrinterSettings device;
  final int widthMm;
  final PrinterGeometry geometry;

  static Future<TicketPrintTarget> open(
    ReceiptPrinter printer,
    ReceiptPrinterSettings target,
    int widthMm, {
    int? heightMm,
  }) async {
    final device = target.withPaperHeight(heightMm);
    return TicketPrintTarget._(
      printer,
      device,
      widthMm,
      await printer.geometry(device, widthMm),
    );
  }

  Future<void> printPage(
    Future<RenderedReceipt> Function(PrinterGeometry) render, {
    required String title,
    String? outputPath,
  }) async {
    final raster = await render(geometry);
    try {
      await printer.send(
        device,
        raster,
        paperMm: widthMm,
        geometry: geometry,
        copies: 1,
        title: title,
        outputPath: outputPath,
      );
    } finally {
      raster.dispose();
    }
  }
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
    if (settings.raw) {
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
      'labelHeightMm': ?settings.labelHeightMm,
    });
    return PrinterGeometry(
      dpi: caps!['dpi'] as int,
      widthDots: caps['widthDots'] as int,
      labelTspl: caps['labelTspl'] == true,
      maxHeightDots: caps['heightDots'] as int?,
      hardwareLeftDots: caps['hardwareLeftDots'] as int? ?? 0,
      hardwareTopDots: caps['hardwareTopDots'] as int? ?? 0,
      leftMarginDots: settings.leftMarginDots,
    );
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
    if (copies < 1 || copies > 10) {
      throw const FormatException('receipt_invalid_copies');
    }
    final bands = await raster.bands(rows: settings.bandRows).toList();
    if (geometry.labelTspl) {
      final heightMm = settings.labelHeightMm;
      if (heightMm == null || settings.transport != 'windows') {
        throw const FormatException('receipt_invalid_printer');
      }
      await channel.invokeMethod<int>('labelTspl', {
        'name': settings.name,
        'title': title,
        'bytes': encodeTsplLabel(
          bands,
          widthMm: paperMm,
          heightMm: heightMm,
          copies: copies,
        ),
      });
    } else if (settings.transport == 'network') {
      final socket = await Socket.connect(
        settings.host!,
        settings.port,
        timeout: const Duration(seconds: 3),
      );
      try {
        socket.add(encodeEscPos(bands, copies: copies));
        await socket.flush().timeout(const Duration(seconds: 15));
        await socket.close().timeout(const Duration(seconds: 3));
      } finally {
        socket.destroy();
      }
    } else if (settings.transport == 'serial') {
      await channel.invokeMethod<int>('serial', {
        'name': settings.name,
        'baudRate': settings.baudRate,
        'bytes': encodeEscPos(bands, copies: copies),
      });
    } else if (settings.raw) {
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
        'labelHeightMm': ?settings.labelHeightMm,
        'dpi': geometry.dpi,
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
      output.add(_blackDots(band));
    }
    output.add([0x1b, 0x64, 3, 0x1d, 0x56, 1]);
  }
  return output.takeBytes();
}

/// The XP-420B keeps media and coordinate settings between jobs. Set the
/// page and origin with the image, leaving the calibrated gap sensor alone.
Uint8List encodeTsplLabel(
  List<ReceiptRasterBand> bands, {
  required int widthMm,
  required int heightMm,
  required int copies,
}) {
  if (widthMm < 1 ||
      widthMm > 108 ||
      heightMm < 1 ||
      heightMm > 300 ||
      copies < 1 ||
      copies > 10 ||
      bands.isEmpty) {
    throw ArgumentError('Invalid label job');
  }
  final output = BytesBuilder(copy: false);
  void command(String text) => output.add(ascii.encode('$text\r\n'));
  command('SIZE $widthMm mm,$heightMm mm');
  command('DIRECTION 1');
  command('REFERENCE 0,0');
  command('CLS');
  final totalRows = bands.fold<int>(0, (sum, band) => sum + band.height);
  var top = 0;
  for (final band in bands) {
    if (band.top != top ||
        band.width != bands.first.width ||
        band.width < 1 ||
        band.height < 1 ||
        band.rgba.length != band.width * band.height * 4) {
      throw ArgumentError('Invalid label raster band');
    }
    final stride = (band.width + 7) ~/ 8;
    // Rotate the entire drawable area, including margins, for front-feed stock.
    final rotatedTop = totalRows - top - band.height;
    output.add(ascii.encode('BITMAP 0,$rotatedTop,$stride,${band.height},0,'));
    final pixels = _blackDots(band, rotate180: true);
    // TSPL uses zero for black and one for white, including right-edge padding.
    for (var i = 0; i < pixels.length; i++) {
      pixels[i] ^= 0xff;
    }
    output.add(pixels);
    command('');
    top += band.height;
  }
  command('PRINT 1,$copies');
  return output.takeBytes();
}

Uint8List _blackDots(ReceiptRasterBand band, {bool rotate180 = false}) {
  final rowBytes = (band.width + 7) ~/ 8;
  final pixels = Uint8List(rowBytes * band.height);
  for (var y = 0; y < band.height; y++) {
    for (var x = 0; x < band.width; x++) {
      final offset = (y * band.width + x) * 4;
      final p = rotate180 ? band.rgba.length - offset - 4 : offset;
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
  return pixels;
}
