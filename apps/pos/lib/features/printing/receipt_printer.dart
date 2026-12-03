import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../core/pos_api.dart';
import '../../core/printer_queue.dart';
import 'receipt_assets.dart' show receiptDirectory;
import 'receipt_data.dart';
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
  String get identity => transport == 'bluetooth'
      ? 'bluetooth:${host?.toLowerCase()}'
      : transport == 'network'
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
  static final _queue = PrinterQueue();
  static Future<void> Function(String, Future<void> Function())? coordinate;

  /// The XP driver can pulse on every GDI job. Disable its queue option before
  /// printing, and send drawer pulses as separate RAW jobs after checkout.
  Future<bool> prepareDriverDrawer(ReceiptPrinterSettings device) async {
    if (device.raw || !Platform.isWindows) return false;
    final args = {'name': device.name};
    final String? option;
    try {
      option = await channel.invokeMethod<String>('drawerOption', args);
    } on MissingPluginException {
      // Native Windows changes require a full rebuild/restart. Older runners
      // can still print receipts even without this optional drawer capability.
      return false;
    } on PlatformException catch (error) {
      // Older runners report unknown methods as PRINT_FAILED instead of
      // NotImplemented. Only ignore that specific compatibility response.
      if (error.code == 'PRINT_FAILED' &&
          error.message == 'Unsupported print operation') {
        return false;
      }
      rethrow;
    }
    if (option == null || option.isEmpty) return false;
    if (option != 'Option1') {
      final result = await Process.run(
        '${Platform.environment['SystemRoot']}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
        ['-NoProfile', '-NonInteractive', '-Command',
          r"Set-PrinterProperty -PrinterName $env:EPOS_DRAWER_QUEUE -PropertyName 'Config:xpCashDrawer' -Value 'Option1' -ErrorAction Stop"],
        environment: {'EPOS_DRAWER_QUEUE': device.name},
      );
      if (result.exitCode != 0 ||
          await channel.invokeMethod<String>('drawerOption', args) != 'Option1') {
        throw const FormatException('printer_disable_auto_drawer');
      }
    }
    return true;
  }

  Future<bool> openCashDrawer(ReceiptPrinterSettings device) async {
    if (device.transport == 'sunmi') {
      await channel.invokeMethod<bool>('sunmiOpenDrawer');
      return true;
    }
    if (!device.raw && !await prepareDriverDrawer(device)) return false;
    // ESC p, connector pin 2, 50 ms on and 500 ms off. No feed or cut.
    await _sendRaw(device, Uint8List.fromList([0x1b, 0x70, 0, 25, 250]),
        'ePOS open cash drawer');
    return true;
  }

  /// Sends one short line directly to this endpoint, including unassigned devices.
  Future<String?> printTest(ReceiptPrinterSettings device) async {
    const text = 'ePOS printer test';
    if (device.raw) {
      final bytes = Uint8List.fromList([
        0x1b, 0x40, ...ascii.encode(text), 0x0a, 0x1b, 0x64, 2,
      ]);
      await _sendRaw(device, bytes, text);
      return null;
    }
    final target = await TicketPrintTarget.open(
      this, device, 58, heightMm: device.labelHeightMm,
    );
    final output = device.name == 'Microsoft Print to PDF'
        ? '${(await receiptDirectory()).path}/printer-test-${DateTime.now().microsecondsSinceEpoch}.pdf'
        : null;
    await target.printPage(
      (geometry) => ReceiptRenderer().render(
        printer: geometry,
        data: ReceiptData({'sale': {'status': 'printer_test'}}),
        layout: const {
          'version': 1,
          'blocks': [{'text': text, 'fit_width': true}],
        },
      ),
      title: text,
      outputPath: output,
    );
    return output;
  }
  @override
  Future<List<String>> printers() async =>
      (await channel.invokeListMethod<String>('printers')) ?? [];
  @override
  Future<PrinterGeometry> geometry(
    ReceiptPrinterSettings settings,
    int paperMm,
  ) async {
    if (settings.transport == 'sunmi') {
      final caps = await channel.invokeMapMethod<String, dynamic>('sunmiGeometry');
      if (caps == null) throw const FormatException('printer_sunmi_unavailable');
      final dpi = caps['dpi'] as int;
      return PrinterGeometry(
        dpi: dpi,
        widthDots: (paperMm * dpi / 25.4).floor().clamp(
          0, (caps['widthDots'] as int).clamp(0, settings.widthDots)),
        leftMarginDots: settings.leftMarginDots,
      );
    }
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
    final stream = raster.bands(rows: settings.bandRows);
    if (settings.raw && !geometry.labelTspl) {
      // Pack each band as it is rendered. A long roll should never require its
      // entire full-color bitmap in memory or separate jobs per raster band.
      final ticket = _EscPosTicket();
      await for (final band in stream) {
        ticket.add(band);
      }
      await _sendRaw(settings, ticket.finish(copies), title);
      return;
    }
    final bands = await stream.toList();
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
    } else {
      if (outputPath == null && settings.labelHeightMm == null) {
        await prepareDriverDrawer(settings);
      }
      await channel.invokeMethod<int>('raster', {
        'name': settings.name,
        'title': title,
        'paperMm': paperMm,
        'labelHeightMm': ?settings.labelHeightMm,
        'dpi': geometry.dpi,
        'width': raster.width,
        'height': raster.height,
        if (raster.singleRoll) 'singleRoll': true,
        'copies': copies,
        'outputPath': ?outputPath,
        'bands': [
          for (final band in bands)
            {'top': band.top, 'height': band.height, 'rgba': band.rgba},
        ],
      });
    }
  }

  Future<void> _sendRaw(
    ReceiptPrinterSettings settings, Uint8List bytes, String title,
  ) {
    // Windows identifies Bluetooth printers by COM port, Android by address.
    // One Bluetooth lane on the host covers both names for the same device.
    final destination = switch (settings.transport) {
      'network' => settings.identity,
      'bluetooth' || 'serial' => 'bluetooth',
      _ => null,
    };
    final shared = coordinate;
    Future<void> write() => _writeRaw(settings, bytes, title);
    return _queue.run(settings.identity, () =>
        destination != null && shared != null ? shared(destination, write) : write());
  }

  Future<void> _writeRaw(
    ReceiptPrinterSettings settings, Uint8List bytes, String title,
  ) async {
    if (settings.transport == 'network') {
      final socket = await _connectPrinter(settings);
      // Read the peer's FIN before opening another connection to this printer.
      // Some embedded print servers keep their read side open indefinitely.
      final finished = socket.drain<void>().then<Object?>((_) => null,
          onError: (Object error) => error);
      try {
        socket.add(bytes);
        await socket.flush().timeout(const Duration(seconds: 60));
        await socket.close().timeout(const Duration(seconds: 3));
        final error = await finished.timeout(const Duration(seconds: 2),
            onTimeout: () => null);
        if (error != null) throw error;
      } finally {
        socket.destroy();
      }
    } else if (settings.transport == 'sunmi') {
      await channel.invokeMethod<int>('sunmiPrint', {
        'bytes': bytes,
      });
    } else if (settings.transport == 'bluetooth') {
      final written = await channel.invokeMethod<int>('bluetoothPrint', {
        'address': settings.host,
        'bytes': bytes,
      });
      if (written != bytes.length) throw const FormatException('receipt_print_failed');
    } else if (settings.transport == 'serial') {
      await channel.invokeMethod<int>('serial', {
        'name': settings.name,
        'baudRate': settings.baudRate,
        'bytes': bytes,
      });
    } else {
      await channel.invokeMethod<int>('raw', {
        'name': settings.name,
        'title': title,
        'bytes': bytes,
      });
    }
  }

  Future<Socket> _connectPrinter(ReceiptPrinterSettings settings) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await Socket.connect(settings.host!, settings.port,
            timeout: const Duration(seconds: 3));
      } on SocketException {
        if (attempt >= 3) rethrow;
        // A single-client print server may still be releasing its last socket.
        // Retrying is safe here because no job bytes have been written.
        await Future<void>.delayed(Duration(milliseconds: 250 * attempt));
      }
    }
  }
}

/// Copies are emitted here only for RAW jobs. The printer driver receives one job.
Uint8List encodeEscPos(List<ReceiptRasterBand> bands, {required int copies}) {
  final ticket = _EscPosTicket();
  for (final band in bands) {
    ticket.add(band);
  }
  return ticket.finish(copies);
}

class _EscPosTicket {
  final output = BytesBuilder(copy: false)..add([0x1b, 0x40, 0x1b, 0x61, 0]);
  int top = 0;

  void add(ReceiptRasterBand band) {
    if (band.top != top ||
        band.height < 1 ||
        band.height > 4096 ||
        band.rgba.length != band.width * band.height * 4) {
      throw ArgumentError('Non-contiguous raster bands');
    }
    top += band.height;
    final rowBytes = (band.width + 7) ~/ 8;
    output.add([
      0x1d, 0x76, 0x30, 0,
      rowBytes & 255, rowBytes >> 8,
      band.height & 255, band.height >> 8,
    ]);
    output.add(_blackDots(band));
  }

  Uint8List finish(int copies) {
    if (top == 0 || copies < 1 || copies > 10) throw ArgumentError('Invalid raster job');
    output.add([0x1b, 0x64, 3, 0x1d, 0x56, 1]);
    final bytes = output.takeBytes();
    if (copies == 1) return bytes;
    final job = BytesBuilder(copy: false);
    for (var i = 0; i < copies; i++) {
      job.add(bytes);
    }
    return job.takeBytes();
  }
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
