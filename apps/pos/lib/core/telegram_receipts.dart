import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../features/printing/receipt_assets.dart';
import '../features/printing/receipt_data.dart';
import '../features/printing/receipt_renderer.dart';
import '../features/printing/receipt_template.dart';
import '../features/printing/templates/pos_receipt.dart';
import '../features/shifts/thermal_report_paper.dart';
import 'pos_api.dart';

enum TelegramSaleFormat { text, image, pdf }

class TelegramSaleDelivery {
  const TelegramSaleDelivery({
    this.format = TelegramSaleFormat.text,
    this.templateKey = '',
  });

  factory TelegramSaleDelivery.fromJson(Object? value) {
    final saved = value is Map ? value : const {};
    return TelegramSaleDelivery(
      format:
          TelegramSaleFormat.values
              .where((mode) => mode.name == saved['format'])
              .firstOrNull ??
          TelegramSaleFormat.text,
      templateKey: saved['template'] is String
          ? saved['template'] as String
          : '',
    );
  }

  final TelegramSaleFormat format;
  final String templateKey;

  Json toJson() => {'format': format.name, 'template': templateKey};

  static Map<String, PosReceiptSettings> receiptTemplates(Json config) {
    final templates = PosReceiptSettings.templates(config);
    return {
      '': templates.first,
      for (final template in templates.skip(1))
        if (template.templateName.trim().isNotEmpty)
          template.templateName.trim().toLowerCase(): template,
    };
  }

  Json templateSettings(Json config) {
    final primary = config['pos_receipt'] as Map? ?? const {};
    final selected = templateKey.isEmpty
        ? null
        : jsonRows(primary['variants'])
              .where(
                (row) =>
                    (row['template_name'] as String?)?.trim().toLowerCase() ==
                    templateKey,
              )
              .firstOrNull;
    return jsonObject(selected ?? primary)
      ..remove('variants')
      ..remove('variants_version');
  }
}

typedef TelegramReceiptPart = ({String extension, Uint8List bytes});

class TelegramReceiptExporter {
  const TelegramReceiptExporter();

  static Future<void> _pending = Future.value();
  static const _pageHeight = 2400;

  Future<List<TelegramReceiptPart>?> export({
    required TelegramSaleFormat format,
    required Json receiptSettings,
    required Json assets,
    required ReceiptData Function() receipt,
    required bool Function() canRender,
  }) => _queue(
    () => _export(
      format: format,
      receiptSettings: receiptSettings,
      assets: assets,
      receipt: receipt,
      canRender: canRender,
    ),
  );

  static Future<T> _queue<T>(Future<T> Function() render) {
    final job = _pending.then((_) => render());
    _pending = job.then<void>((_) {}, onError: (Object _) {});
    return job;
  }

  Future<Uint8List?> exportReportPdf({
    required List<TicketLine> lines,
    required bool Function() canRender,
  }) => _queue(() async {
    final pages = await renderTelegramWhenIdle(
      canRender,
      () async => ThermalReportPage.paginate(lines),
    );
    if (pages == null) return null;
    final parts = <TelegramReceiptPart>[];
    for (final page in pages) {
      final band = await renderTelegramWhenIdle(canRender, () async {
        const scale = 1.6;
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)..scale(scale);
        const width = ThermalReportPage.paperWidth;
        page.paint(canvas, ui.Size(width, page.height));
        final rendered = RenderedReceipt(
          recorder.endRecording(),
          (width * scale).ceil(),
          (page.height * scale).ceil(),
          const [],
        );
        try {
          return await rendered.rasterBand(0, rendered.height);
        } finally {
          rendered.dispose();
        }
      });
      if (band == null) return null;
      parts.add(await _compressBand(band, forPdf: true));
    }
    return _compressedPdf(parts, 80);
  });

  Future<List<TelegramReceiptPart>?> _export({
    required TelegramSaleFormat format,
    required Json receiptSettings,
    required Json assets,
    required ReceiptData Function() receipt,
    required bool Function() canRender,
  }) async {
    if (!canRender()) return null;
    final assetCache = ReceiptAssets.instance;
    final selected = ReceiptAssets.needsExtraction(receiptSettings)
        ? await assetCache.extractLegacy(assets, receiptSettings)
        : receiptSettings;
    final scope = {...assets, 'pos_receipt': selected};
    final settings = PosReceiptSettings.fromConfig(scope);
    // A temporarily unavailable logo should never delay the rest of the bill.
    final logo = settings.showLogo
        ? await receiptLogo(scope).onError<FormatException>((_, _) => null)
        : null;
    try {
      await ReceiptFonts.load();
      final rendered = await renderTelegramWhenIdle(canRender, () {
        final data = receipt()..validateEvent(ReceiptPrintEvent.closeSale);
        return ReceiptRenderer().render(
          data: data,
          layout: {
            ...settings.template.layout,
            'date_format': 'DD/MM/YYYY HH:mm',
          },
          logo: logo,
          printer: PrinterGeometry(
            dpi: 180,
            widthDots: settings.paperMm == 58 ? 340 : 512,
          ),
        );
      });
      if (rendered == null) return null;
      try {
        final parts = <TelegramReceiptPart>[];
        for (var top = 0; top < rendered.height;) {
          final end = _pageEnd(rendered, top);
          final band = await renderTelegramWhenIdle(
            canRender,
            () => rendered.rasterBand(top, end - top),
          );
          if (band == null) return null;
          parts.add(
            await _compressBand(band, forPdf: format == TelegramSaleFormat.pdf),
          );
          top = end;
        }
        return format == TelegramSaleFormat.pdf
            ? [
                (
                  extension: 'pdf',
                  bytes: await _compressedPdf(parts, settings.paperMm),
                ),
              ]
            : parts;
      } finally {
        rendered.dispose();
      }
    } finally {
      logo?.dispose();
    }
  }

  static int _pageEnd(RenderedReceipt receipt, int top) {
    final limit = math.min(top + _pageHeight, receipt.height);
    if (limit == receipt.height) return limit;
    var cut = limit;
    while (cut > top + _pageHeight ~/ 2) {
      var before = cut;
      for (final record in receipt.records) {
        final start = record.bounds.top.floor();
        if (start < cut && record.bounds.bottom.ceil() > cut) {
          before = math.min(before, start);
        }
      }
      if (before == cut) return cut;
      cut = before;
    }
    return limit;
  }
}

// Flutter's canvas and text shaping belong to the UI isolate. Schedule only
// those steps at idle priority, and recheck the register before drawing.
Future<T?> renderTelegramWhenIdle<T>(
  bool Function() ready,
  Future<T> Function() draw,
) {
  var started = false;
  var expired = false;
  final task = SchedulerBinding.instance.scheduleTask<T?>(
    () async {
      if (expired || !ready()) return null;
      started = true;
      return draw();
    },
    Priority.idle,
    debugLabel: 'Telegram receipt',
  );
  return task.timeout(
    const Duration(seconds: 3),
    onTimeout: () {
      expired = true;
      return started ? task : null;
    },
  );
}

Future<TelegramReceiptPart> _compressBand(
  ReceiptRasterBand band, {
  required bool forPdf,
}) {
  final pixels = TransferableTypedData.fromList([band.rgba]);
  final width = band.width;
  final height = band.height;
  return Isolate.run(() {
    final raster = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: pixels.materialize(),
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    ).convert(numChannels: 3);
    final jpeg = img.encodeJpg(
      raster,
      quality: 84,
      chroma: img.JpegChroma.yuv420,
    );
    // Embedding JPEG in the PDF preserves the compressed image stream.
    if (forPdf) return (extension: 'jpg', bytes: jpeg);
    final png = img.encodePng(raster, level: 9);
    return png.length <= jpeg.length
        ? (extension: 'png', bytes: png)
        : (extension: 'jpg', bytes: jpeg);
  });
}

Future<Uint8List> _compressedPdf(
  List<TelegramReceiptPart> parts,
  int paperMm,
) => Isolate.run(() async {
  final document = pw.Document(deflate: ZLibEncoder(level: 9).convert);
  final width = paperMm * PdfPageFormat.mm;
  for (final part in parts) {
    final page = pw.MemoryImage(part.bytes);
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(width, width * page.height! / page.width!),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(page, fit: pw.BoxFit.fill),
      ),
    );
  }
  return document.save();
});
