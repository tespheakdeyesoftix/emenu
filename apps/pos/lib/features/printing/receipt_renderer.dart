import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:barcode/barcode.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

import '../../core/pos_api.dart';
import 'receipt_data.dart';
import 'receipt_bill_info.dart';
import 'receipt_fields.dart';

class ReceiptFonts {
  static Future<void>? _fontRegistration;
  static Future<void> load() => _fontRegistration ??= _load().catchError((
    Object error,
    StackTrace stack,
  ) {
    _fontRegistration = null;
    Error.throwWithStackTrace(error, stack);
  });

  static Future<ByteData> _fontBytes(String filename) async {
    final key = 'assets/fonts/$filename';
    try {
      return await rootBundle.load(key);
    } on FlutterError {
      // A Windows debug session can have a stale asset bundle after hot reload.
      if (!Platform.isWindows) rethrow;
      final directory = File(Platform.resolvedExecutable).parent;
      final packaged = File('${directory.path}/data/flutter_assets/$key');
      if (!await packaged.exists()) rethrow;
      return ByteData.sublistView(await packaged.readAsBytes());
    }
  }

  static Future<void> _load() async {
    for (final entry in {
      'Receipt Latin': 'Arimo.ttf',
      'Receipt Khmer': 'NotoSansKhmer.ttf',
      'Receipt Moul': 'Moul-Regular.ttf',
      'Receipt Symbols': 'NotoSansSymbols2-Regular.ttf',
      for (final weight in ['Regular', 'Bold']) ...{
        'Battambang $weight': 'Battambang-$weight.ttf',
        'Noto Sans $weight': 'NotoSans-$weight.ttf',
      },
    }.entries) {
      final loader = FontLoader(entry.key);
      loader.addFont(_fontBytes(entry.value));
      await loader.load();
    }
  }
}

class PrinterGeometry {
  const PrinterGeometry({
    required this.dpi,
    required this.widthDots,
    this.labelTspl = false,
    this.leftMarginDots = 0,
    this.hardwareLeftDots = 0,
    this.hardwareTopDots = 0,
    this.maxHeightDots,
  });
  final int dpi, widthDots, leftMarginDots;
  final bool labelTspl;
  /// Location of the drawable raster's origin on the physical page.
  final int hardwareLeftDots, hardwareTopDots;
  final int? maxHeightDots;
  double points(num value) => value * dpi / 72;
  double mm(num value) => value * dpi / 25.4;
  void validate({bool label = false}) {
    if (dpi < 72 ||
        dpi > 1200 ||
        widthDots < (label ? 1 : 128) ||
        widthDots > 5000 ||
        leftMarginDots < 0 ||
        leftMarginDots >= widthDots - (label ? mm(4).ceil() : 64)) {
      throw const FormatException('receipt_invalid_printer');
    }
  }
}

class ReceiptPaintRecord {
  const ReceiptPaintRecord(
    this.text,
    this.bounds,
    this.sizePt,
    this.bold,
    this.font,
  );
  final String text, font;
  final ui.Rect bounds;
  final double sizePt;
  final bool bold;
}

class ReceiptRasterBand {
  const ReceiptRasterBand(this.top, this.width, this.height, this.rgba);
  final int top, width, height;
  final Uint8List rgba;
}

class RenderedReceipt {
  RenderedReceipt(this.picture, this.width, this.height, this.records, {this.singleRoll = false});
  final bool singleRoll;
  final ui.Picture picture;
  final int width, height;
  final List<ReceiptPaintRecord> records;

  /// Render each band directly from the shaped picture at printer resolution.
  Stream<ReceiptRasterBand> bands({int rows = 256}) async* {
    if (rows < 1 || rows > 4096) throw ArgumentError.value(rows);
    for (var y = 0; y < height; y += rows) {
      final count = math.min(rows, height - y);
      yield await rasterBand(y, count);
    }
  }

  Future<ReceiptRasterBand> rasterBand(int top, int rows) async {
    if (top < 0 || rows < 1 || top + rows > height) {
      throw RangeError('Receipt band exceeds the rendered height');
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
    canvas.translate(0, -top.toDouble());
    canvas.drawPicture(picture);
    final slice = recorder.endRecording();
    try {
      final image = await slice.toImage(width, rows);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (bytes == null) throw StateError('Receipt raster unavailable');
        return ReceiptRasterBand(
          top, width, rows,
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      } finally {
        image.dispose();
      }
    } finally {
      slice.dispose();
    }
  }

  Future<Uint8List> png() async {
    final image = await picture.toImage(width, height);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) throw StateError('Receipt preview unavailable');
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  }

  void dispose() => picture.dispose();
}

class _Style {
  const _Style(this.font, this.points, this.bold, this.align, this.color);
  final String font;
  final double points;
  final bool bold;
  final ui.TextAlign align;
  final ui.Color color;
  _Style merge(Json block) => _Style(
    block['font'] as String? ?? font,
    (block['size_pt'] as num?)?.toDouble() ?? points,
    block['bold'] as bool? ?? bold,
    switch (block['align']) {
      'left' => ui.TextAlign.left,
      'center' => ui.TextAlign.center,
      'right' => ui.TextAlign.right,
      _ => align,
    },
    block['color'] is String
        ? ui.Color(
            int.parse(
              'ff${(block['color'] as String).substring(1)}',
              radix: 16,
            ),
          )
        : color,
  );
}

class ReceiptRenderer {
  Future<RenderedReceipt> render({
    required ReceiptData data,
    required Json layout,
    required PrinterGeometry printer,
    ui.Image? logo,
    ui.Image? bankQr,
  }) async {
    printer.validate(label: data.status == 'label');
    if (layout['version'] != 1 || layout['blocks'] is! List) {
      throw const FormatException('receipt_invalid_layout');
    }
    await ReceiptFonts.load();
    return _paint(data, layout, printer, logo, data.status == 'bill_requested' ? bankQr : null);
  }

  RenderedReceipt _paint(
    ReceiptData data,
    Json layout,
    PrinterGeometry printer,
    ui.Image? logo,
    ui.Image? bankQr,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
    final engine = _Layout(
      canvas,
      ReceiptFields(data, layout),
      printer,
      logo,
      bankQr,
    );
    final root = const _Style(
      'Noto Sans Khmer',
      10,
      false,
      ui.TextAlign.left,
      ui.Color(0xff000000),
    ).merge(layout);
    final inset = printer.mm((layout['inset_mm'] as num?) ?? 2);
    final bottom = engine.blocks(
      jsonRows(layout['blocks']),
      {},
      root,
      printer.leftMarginDots + inset,
      inset,
      printer.widthDots - printer.leftMarginDots - 2 * inset,
    );
    if (bottom > 200000) {
      recorder.endRecording().dispose();
      throw const FormatException('receipt_too_long');
    }
    return RenderedReceipt(
      recorder.endRecording(),
      printer.widthDots,
      math.max(1, (bottom + inset).ceil()),
      engine.records,
    );
  }
}

class _Layout {
  _Layout(this.canvas, this.fields, this.printer, this.logo, this.bankQr);
  final ui.Canvas canvas;
  final ReceiptFields fields;
  final PrinterGeometry printer;
  final ui.Image? logo;
  final ui.Image? bankQr;
  final records = <ReceiptPaintRecord>[];

  TextStyle textStyle(_Style style, {bool useSelectedFace = false}) {
    final family = switch (style.font) {
      'Battambang' => 'Battambang ${style.bold ? 'Bold' : 'Regular'}',
      'Kh Muol' => 'Receipt Moul',
      _ => 'Receipt Khmer',
    };
    return TextStyle(
      fontFamily: useSelectedFace ? family : 'Receipt Latin',
      fontFamilyFallback: [
        if (!useSelectedFace && style.font == 'Kh Muol') 'Kh Muol',
        if (useSelectedFace) 'Receipt Latin' else family,
        'Receipt Khmer',
        'Receipt Symbols',
      ],
      fontVariations: [ui.FontVariation('wght', style.bold ? 700 : 400)],
      fontSize: printer.points(style.points),
      fontWeight: style.bold ? FontWeight.w700 : FontWeight.w400,
      height: 1.375,
      color: style.color,
    );
  }

  double text(
    String value,
    _Style style,
    double x,
    double y,
    double width, {
    List<InlineSpan>? spans,
    bool useSelectedFace = false,
    bool fitWidth = false,
    bool strikeThrough = false,
  }) {
    if (value.isEmpty && spans == null) return y;
    final painter = TextPainter(
      text: TextSpan(
        text: spans == null ? value : null,
        style: textStyle(style, useSelectedFace: useSelectedFace).copyWith(
          decoration: strikeThrough ? ui.TextDecoration.lineThrough : null,
        ),
        children: spans,
      ),
      textAlign: style.align,
      // CSS uses the requested line-height even when a Khmer/symbol fallback
      // has taller font metrics. Keep each line on that same baseline grid.
      strutStyle: StrutStyle(
        fontFamily: 'Noto Sans Regular',
        fontSize: printer.points(style.points),
        height: 1.375,
        leading: 0,
        forceStrutHeight: style.font != 'Kh Muol',
      ),
      textDirection: ui.TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    );
    final slot = math.max(1.0, width);
    var layoutWidth = slot;
    if (fitWidth) {
      painter.layout();
      // Measure shaped text before wrapping. Keep explicit line breaks.
      layoutWidth = math.max(slot, painter.maxIntrinsicWidth.ceilToDouble());
    }
    painter.layout(minWidth: layoutWidth, maxWidth: layoutWidth);
    final scale = slot / layoutWidth;
    // Keep neighboring labels and values on the same baseline after scaling.
    final top = scale < 1
        ? y +
              painter.computeDistanceToActualBaseline(
                    ui.TextBaseline.alphabetic,
                  ) *
                  (1 - scale)
        : y;
    if (scale < 1) {
      canvas.save();
      canvas.translate(x, top);
      canvas.scale(scale);
      painter.paint(canvas, ui.Offset.zero);
      canvas.restore();
    } else {
      painter.paint(canvas, ui.Offset(x, y));
    }
    final height = painter.height * scale;
    records.add(
      ReceiptPaintRecord(
        value,
        ui.Rect.fromLTWH(x, top, width, height),
        style.points * scale,
        style.bold,
        style.font,
      ),
    );
    final bottom = top + height;
    painter.dispose();
    return bottom;
  }

  double blocks(
    List<Json> blocks,
    Json scope,
    _Style inherited,
    double x,
    double y,
    double width,
  ) {
    var cursor = y;
    for (final block in blocks) {
      if (!fields.visible(block, scope)) continue;
      final bottom = this.block(
        block,
        scope,
        inherited.merge(block),
        x,
        cursor,
        width,
      );
      cursor = math.max(cursor, bottom);
    }
    return cursor;
  }

  double receiptNumberCode(String mode, double x, double y, double width) {
    final number = fields.raw('bill.number')?.toString() ?? '';
    if (number.trim().isEmpty) return y;
    final qr = mode == 'qr';
    final encoder = qr ? Barcode.qrCode() : Barcode.code128();
    // Code 128 cannot represent every Unicode receipt number.
    if (!qr && !encoder.isValid(number)) {
      return receiptNumberCode('qr', x, y, width);
    }
    final bars = encoder
        .make(number, width: 1, height: 1, drawText: false)
        .whereType<BarcodeBar>()
        .where((bar) => bar.black)
        .toList();
    // QR rows are one module high. Code 128 includes single-module bars.
    final unit = qr
        ? bars.first.height
        : bars.map((bar) => bar.width).reduce(math.min);
    final modules = (1 / unit).round();
    final quiet = qr ? 4 : 10;
    final maxDots = width.floor() ~/ (modules + 2 * quiet);
    if (!qr && maxDots < 1) return receiptNumberCode('qr', x, y, width);
    final dots = math.min(maxDots, math.max(1, printer.mm(qr ? 0.8 : 0.33).round()));
    if (dots == 0) return y;
    final symbolWidth = dots * modules;
    final height = qr ? symbolWidth : printer.mm(7).round();
    final left = (x + (width - symbolWidth) / 2).round();
    final gap = qr ? quiet * dots : printer.mm(2).ceil();
    final top = y.ceil() + gap;
    final ink = ui.Paint()..isAntiAlias = false;
    for (final bar in bars) {
      canvas.drawRect(
        ui.Rect.fromLTRB(
          left + (bar.left * symbolWidth).roundToDouble(),
          top + (bar.top * height).roundToDouble(),
          left + ((bar.left + bar.width) * symbolWidth).roundToDouble(),
          top + ((bar.top + bar.height) * height).roundToDouble(),
        ),
        ink,
      );
    }
    return (top + height + gap).toDouble();
  }

  double block(
    Json block,
    Json scope,
    _Style style,
    double x,
    double y,
    double width,
  ) {
    if (block['receipt_number_code'] case 'barcode' || 'qr') {
      return receiptNumberCode(block['receipt_number_code'] as String, x, y, width);
    }
    if (block.containsKey('bill_cell')) {
      final cell = BillInfoCell.read(block['bill_cell']);
      if (cell == null) return y;
      final value = fields.billCellValue(cell, scope);
      if (value.trim().isEmpty) return y;
      final label = cell.label.trim();
      final valueStyle = style.merge({
        'align': cell.valueAlign.name,
        'bold': cell.field == BillInfoField.number,
      });
      final labelStyle = style.merge({'align': cell.labelAlign.name});
      double fit(
        String content,
        _Style face,
        double left,
        double top,
        double available,
      ) => text(content, face, left, top, available, fitWidth: true);
      if (block['column_cells'] case final List peers) {
        final alignedValue = valueStyle.merge({'align': 'left'});
        double measure(String content, _Style face) => TextPainter.computeWidth(
          text: TextSpan(text: content, style: textStyle(face)),
          textDirection: ui.TextDirection.ltr,
        );
        var widestLabel = 0.0, widestValue = 0.0;
        for (final peer
            in peers.map(BillInfoCell.read).whereType<BillInfoCell>()) {
          final content = fields.billCellValue(peer, scope);
          if (content.trim().isEmpty) continue;
          widestLabel = math.max(
            widestLabel,
            measure(peer.label.trim(), labelStyle),
          );
          widestValue = math.max(
            widestValue,
            measure(
              content,
              style.merge({'bold': peer.field == BillInfoField.number}),
            ),
          );
        }
        if (widestLabel == 0) return fit(value, alignedValue, x, y, width);
        final gap = printer.points(2);
        final slot =
            widestLabel *
            math.min(1.0, (width - gap) / (widestLabel + widestValue));
        return math.max(
          fit(label, labelStyle, x, y, slot),
          fit(value, alignedValue, x + slot + gap, y, width - slot - gap),
        );
      }
      if (label.isEmpty) return fit(value, valueStyle, x, y, width);
      if (cell.stacked) {
        final next = fit(label, labelStyle, x, y, width);
        return fit(value, valueStyle, x, next, width);
      }
      if (cell.labelAlign == cell.valueAlign) {
        return fit('$label $value', valueStyle, x, y, width);
      }
      final gap = printer.points(2);
      final half = (width - gap) / 2;
      return math.max(
        fit(label, labelStyle, x, y, half),
        fit(value, valueStyle, x + half + gap, y, half),
      );
    }
    if (block['text'] case final String value) {
      // CSS whitespace-pre-line collapses horizontal whitespace, keeping lines.
      return text(
        fields.interpolate(value, scope).replaceAll(RegExp(r'[^\S\n]+'), ' '),
        style,
        x,
        y,
        width,
        useSelectedFace: block['use_selected_face'] == true,
        fitWidth: block['fit_width'] == true,
        strikeThrough: block['strike_when'] is String &&
            fields.raw(block['strike_when'] as String, scope) == true,
      );
    }
    if (block['divider'] == true) {
      // HTML: my-1 border-t border-dashed (4px margins, 1px border).
      final inset = printer.points(3), stroke = printer.points(.75);
      final dash = printer.points(2.25);
      final paint = ui.Paint()
        ..color = style.color
        ..strokeWidth = stroke;
      for (var left = x; left < x + width; left += dash * 2) {
        canvas.drawLine(
          ui.Offset(left, y + inset + stroke / 2),
          ui.Offset(math.min(left + dash, x + width), y + inset + stroke / 2),
          paint,
        );
      }
      return y + inset * 2 + stroke;
    }
    if (block['logo_mm'] case final num mm) {
      final isQr = block['image'] == 'bank_qr';
      final logo = isQr ? bankQr : this.logo;
      final beside = jsonRows(block['beside']);
      if (logo == null) return blocks(beside, scope, style, x, y, width);
      if (isQr) y += printer.mm(3);
      final gap = printer.mm(2);
      final available = isQr
          ? width - printer.mm(6)
          : beside.isEmpty
          ? width
          : (width - gap) / 2;
      var logoWidth = math.min(available, printer.mm(mm));
      if (block['max_height_mm'] case final num limit) {
        logoWidth = math.min(
          logoWidth,
          printer.mm(limit) * logo.width / logo.height,
        );
      }
      final height = logoWidth * logo.height / logo.width;
      var bottom = y + height;
      if (beside.isNotEmpty) {
        final inset = logoWidth + gap;
        bottom = math.max(
          bottom,
          blocks(
            beside,
            scope,
            style.merge({'align': 'left'}),
            x + inset,
            y,
            width - inset,
          ),
        );
      }
      final left = beside.isNotEmpty
          ? x
          : style.align == ui.TextAlign.right
          ? x + width - logoWidth
          : style.align == ui.TextAlign.center
          ? x + (width - logoWidth) / 2
          : x;
      canvas.drawImageRect(
        logo,
        ui.Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
        ui.Rect.fromLTWH(
          left,
          y + (bottom - y - height) / 2,
          logoWidth,
          height,
        ),
        ui.Paint()
          ..filterQuality = isQr
              ? ui.FilterQuality.none
              : ui.FilterQuality.high,
      );
      return bottom + printer.mm(block['gap_after_mm'] as num? ?? 0);
    }
    if (block['summary_amount'] case final String field) {
      final inset = width * ((block['left_inset_percent'] as num?) ?? 0) / 100;
      final label = fields.interpolate(block['label'] as String, scope);
      final amount = fields.format(field, scope);
      final gap = printer.points(3);
      final available = width - inset - gap;
      double measure(String value) =>
          TextPainter.computeWidth(
            text: TextSpan(text: value, style: textStyle(style)),
            textDirection: ui.TextDirection.ltr,
          ).ceilToDouble() +
          1;
      final naturalAmount = measure(amount);
      final amountWidth =
          naturalAmount *
          math.min(1.0, available / (measure(label) + naturalAmount));
      return math.max(
        text(
          label,
          style,
          x + inset,
          y,
          available - amountWidth,
          fitWidth: true,
        ),
        text(
          amount,
          style.merge({'align': 'right'}),
          x + width - amountWidth,
          y,
          amountWidth,
          fitWidth: true,
        ),
      );
    }
    if (block['columns'] case final List columns) {
      final weights =
          (block['widths'] as List?)?.cast<num>() ??
          List<num>.filled(columns.length, 1);
      final sum = weights.fold<num>(0, (a, b) => a + b);
      final gap = printer.points(3); // HTML grid gap-1 = 4 CSS pixels.
      final available = width - gap * (columns.length - 1);
      var left = x, bottom = y;
      for (var i = 0; i < columns.length; i++) {
        final cellWidth = available * weights[i] / sum;
        bottom = math.max(
          bottom,
          blocks(jsonRows(columns[i]), scope, style, left, y, cellWidth),
        );
        left += cellWidth + gap;
      }
      return bottom;
    }
    if (block['each'] case final String source) {
      var bottom = y;
      final rows = switch (source) {
        'taxes' => fields.data.taxLines,
        'discounts' => fields.data.discountLines(
          productLabel: fields.format('business.summary_discount', scope),
          billLabel: fields.format('business.summary_billDiscount', scope),
        ),
        _ => jsonRows(fields.data.value[source]),
      };
      final key = switch (source) {
        'taxes' => 'tax',
        'discounts' => 'discount_line',
        'payments' => 'payment',
        _ => 'product',
      };
      for (final row in rows) {
        bottom = blocks(
          jsonRows(block['blocks']),
          {...scope, key: row},
          style,
          x,
          bottom,
          width,
        );
      }
      return bottom;
    }
    final payment = block.containsKey('payments');
    final columns = jsonRows(block[payment ? 'payments' : 'items']);
    if (columns.isEmpty) throw const FormatException('receipt_invalid_layout');
    final sum = columns.fold<num>(0, (sum, row) => sum + (row['width'] as num));
    final gap = printer.points(block['column_gap_pt'] as num? ?? 0);
    final headerPadding = printer.points(3);
    final rowPadding = printer.points(block['row_padding_pt'] as num? ?? 3);
    final header = jsonObject(block['header'] ?? {});
    final inset = printer.points(header['inset_pt'] as num? ?? 0);
    final available = width - gap * (columns.length - 1) - inset * 2;
    double row(
      List<String> values,
      double top,
      _Style rowStyle, {
      Json? product,
      bool heading = false,
      bool firstItem = false,
    }) {
      var left = x + inset, bottom = top;
      final useSelectedFace =
          block.containsKey('font') || (heading && header.containsKey('font'));
      final painters = <void Function()>[];
      for (var i = 0; i < columns.length; i++) {
        final col = columns[i];
        final cellWidth = available * (col['width'] as num) / sum;
        final field = col['field'] as String;
        final align =
            col['align'] ?? (field == 'description' ? 'left' : 'right');
        final cellStyle = rowStyle.merge({'align': align});
        List<InlineSpan>? description;
        if (!heading && field == 'description' && product != null) {
          description = describe(
            jsonRows(block['description']),
            {...scope, 'product': product},
            cellStyle,
            width: cellWidth,
            useSelectedFace: useSelectedFace,
          );
        }
        final spans = description ?? [TextSpan(text: values[i])];
        final painter =
            TextPainter(
              text: TextSpan(
                style: textStyle(cellStyle, useSelectedFace: useSelectedFace),
                children: spans,
              ),
              textAlign: cellStyle.align,
              strutStyle: StrutStyle(
                fontFamily: 'Noto Sans Regular',
                fontSize: printer.points(cellStyle.points),
                height: 1.375,
                leading: 0,
                forceStrutHeight:
                    !useSelectedFace || cellStyle.font == 'Noto Sans Khmer',
              ),
              textDirection: ui.TextDirection.ltr,
              textScaler: TextScaler.noScaling,
            )..layout(
              minWidth: math.max(1, cellWidth),
              maxWidth: math.max(1, cellWidth),
            );
        if (block['fit_numeric_cells'] == true &&
            field != 'description' &&
            !(heading && col['wrap_heading'] == true) &&
            painter.maxIntrinsicWidth > cellWidth) {
          painter.textScaler = TextScaler.linear(
            cellWidth / painter.maxIntrinsicWidth,
          );
          painter.layout(minWidth: cellWidth, maxWidth: cellWidth);
        }
        final topPadding = heading
            ? inset
            : firstItem
            ? headerPadding
            : rowPadding;
        final point = ui.Offset(left, top + topPadding);
        bottom = math.max(
          bottom,
          point.dy + painter.height + (heading ? headerPadding : rowPadding),
        );
        records.add(
          ReceiptPaintRecord(
            painter.text!.toPlainText(),
            ui.Rect.fromLTWH(point.dx, point.dy, painter.width, painter.height),
            cellStyle.points,
            cellStyle.bold,
            cellStyle.font,
          ),
        );
        painters.add(() {
          painter.paint(canvas, point);
          painter.dispose();
        });
        left += cellWidth + gap;
      }
      if (heading && header['background'] is String) {
        final color = ui.Color(
          int.parse(
            'ff${(header['background'] as String).substring(1)}',
            radix: 16,
          ),
        );
        canvas.drawRect(
          ui.Rect.fromLTRB(x, top, x + width, bottom),
          ui.Paint()..color = color,
        );
      }
      for (final paint in painters) {
        paint();
      }
      if (heading && header['underline'] == true) {
        final borderGap = printer.points(header['border_gap_pt'] as num? ?? 0);
        bottom += borderGap;
        canvas.drawLine(
          ui.Offset(x, bottom),
          ui.Offset(x + width, bottom),
          ui.Paint()
            ..color = borderGap > 0 ? style.color : rowStyle.color
            ..strokeWidth = printer.points(.75),
        );
      }
      return bottom;
    }

    var bottom = row(
      columns.map((col) => col['label'] as String? ?? '').toList(),
      y,
      style.merge({'bold': true, ...header}),
      heading: true,
    );
    final rows = !payment && block['group_products'] == true
        ? fields.groupedProducts()
        : jsonRows(fields.data.value[payment ? 'payments' : 'products']);
    for (final (index, value) in rows.indexed) {
      if (index > 0 && block['item_divider'] == true) {
        canvas.drawLine(
          ui.Offset(x, bottom),
          ui.Offset(x + width, bottom),
          ui.Paint()
            ..color = style.color
            ..strokeWidth = printer.points(.5),
        );
      }
      final rowScope = {...scope, payment ? 'payment' : 'product': value};
      bottom = row(
        columns
            .map(
              (col) => col['field'] == 'description'
                  ? ''
                  : fields.format(col['field'] as String, rowScope),
            )
            .toList(),
        bottom,
        style,
        product: payment ? null : value,
        firstItem: index == 0,
      );
    }
    return bottom;
  }

  List<InlineSpan> describe(
    List<Json> parts,
    Json scope,
    _Style style, {
    required double width,
    required bool useSelectedFace,
  }) {
    if (parts.isEmpty) {
      parts = [
        {'field': 'name'},
      ];
    }
    final spans = <InlineSpan>[];
    var previousInline = false;
    for (final part in parts) {
      if (part['when'] == 'is_free' &&
          fields.raw('product.is_free', scope) != true) {
        continue;
      }
      final value = part['text'] is String
          ? fields.interpolate(part['text'] as String, scope)
          : fields.format(part['field'] as String, scope);
      if (value.isEmpty ||
          value.trim().toLowerCase() ==
              (part['hide_if'] as String?)?.trim().toLowerCase()) {
        continue;
      }
      final separator = spans.isEmpty
          ? ''
          : part['inline'] == true && previousInline
          ? ' '
          : '\n';
      var content = "${part['prefix'] ?? ''}$value";
      var face = textStyle(style.merge(part), useSelectedFace: useSelectedFace);
      if (part['field'] == 'product.discount_detail') {
        content = content.replaceAll(RegExp(r'[\r\n]+'), ' ');
        final measured = TextPainter.computeWidth(
          text: TextSpan(text: content, style: face),
          textDirection: ui.TextDirection.ltr,
        );
        final available = math.max(1.0, width - 1);
        if (measured > available) {
          face = face.copyWith(fontSize: face.fontSize! * available / measured);
        }
      }
      spans.add(
        TextSpan(
          text: '$separator$content',
          style: face,
        ),
      );
      previousInline = part['inline'] == true;
    }
    return spans;
  }
}
