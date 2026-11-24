import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

enum TicketStyle { text, title, section, total }

class TicketLine {
  const TicketLine(this.label, [this.amount, this.style = TicketStyle.text]);
  const TicketLine.title(this.label) : amount = null, style = TicketStyle.title;
  const TicketLine.section(this.label)
    : amount = null,
      style = TicketStyle.section;
  final String label;
  final String? amount;
  final TicketStyle style;

  // Measure and draw with Flutter's text engine so Khmer shapes identically on paper.
  double layout(double width, {Canvas? canvas, double y = 0}) {
    final section = style == TicketStyle.section;
    final title = style == TicketStyle.title;
    final top = section ? 12.0 : 2.0;
    final gap = amount == null ? 0.0 : 8.0;
    TextPainter text(String value, double maxWidth, TextAlign align) {
      return TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            fontFamily: 'Noto Sans Khmer',
            fontSize: title ? 17 : 12.5,
            height: 1.36,
            fontWeight: style == TicketStyle.text
                ? FontWeight.w500
                : FontWeight.w700,
            color: Colors.black,
          ),
        ),
        textAlign: align,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxWidth);
    }

    final value = amount == null
        ? null
        : text(amount!, width * .48, TextAlign.right);
    final labelWidth = width - (value?.width ?? 0) - gap;
    final left = text(
      label,
      labelWidth,
      title ? TextAlign.center : TextAlign.left,
    );
    if (canvas != null) {
      if (section) {
        canvas.drawLine(
          Offset(0, y + 5),
          Offset(width, y + 5),
          Paint()..strokeWidth = .8,
        );
      }
      left.paint(canvas, Offset(title ? (width - left.width) / 2 : 0, y + top));
      value?.paint(canvas, Offset(width - value.width, y + top));
    }
    final height = math.max(left.height, value?.height ?? 0.0) + top + 2;
    left.dispose();
    value?.dispose();
    return height;
  }
}

class ThermalReportPage extends CustomPainter {
  ThermalReportPage._(this.height, this.lines);
  final double height;
  final List<TicketLine> lines;
  static const _paperWidthMm = 80.0;
  static const _unitsPerMm = 4.0;
  static const _width = _paperWidthMm * _unitsPerMm;
  static const margin = 14.0;

  static List<ThermalReportPage> paginate(
    List<TicketLine> lines, {
    required String identifier,
  }) {
    const inner = _width - 2 * margin;
    final pages = <ThermalReportPage>[];
    var batch = <TicketLine>[];
    var height = margin * 2;
    for (final (index, line) in lines.indexed) {
      final lineHeight = line.layout(inner);
      final next = line.style == TicketStyle.section && index + 1 < lines.length
          ? lines[index + 1].layout(inner)
          : 0.0;
      // Bound raster memory on long days and keep section headings with their first row.
      if (batch.isNotEmpty && height + lineHeight + next > 960) {
        pages.add(ThermalReportPage._(height.ceilToDouble(), batch));
        batch = [];
        height = margin * 2;
      }
      batch.add(line);
      height += lineHeight;
    }
    if (batch.isNotEmpty) {
      pages.add(ThermalReportPage._(height.ceilToDouble(), batch));
    }
    if (pages.length < 2) return pages;
    return [
      for (final (index, page) in pages.indexed)
        page._withFooter(
          TicketLine(identifier, '${index + 1} / ${pages.length}'),
        ),
    ];
  }

  ThermalReportPage _withFooter(TicketLine footer) => ThermalReportPage._(
    height + footer.layout(_width - 2 * margin).ceilToDouble(),
    [...lines, footer],
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    canvas.save();
    canvas.translate(margin, margin);
    var y = 0.0;
    for (final line in lines) {
      y += line.layout(_width - 2 * margin, canvas: canvas, y: y);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ThermalReportPage oldDelegate) => oldDelegate != this;

  Widget preview() => Semantics(
    label: lines.map((line) => [line.label, ?line.amount].join(' ')).join('\n'),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: CustomPaint(size: Size(_width, height), painter: this),
    ),
  );

  static Future<bool> printPages(
    List<ThermalReportPage> pages,
    String name,
  ) async {
    final document = pw.Document();
    PdfPageFormat format(ThermalReportPage page) => PdfPageFormat(
      _paperWidthMm * PdfPageFormat.mm,
      page.height / _unitsPerMm * PdfPageFormat.mm,
    );
    for (final page in pages) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(2);
      page.paint(canvas, Size(_width, page.height));
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(
          (_width * 2).ceil(),
          (page.height * 2).ceil(),
        );
        try {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          if (png == null) throw StateError('Report image unavailable');
          final raster = pw.MemoryImage(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
          document.addPage(
            pw.Page(
              pageFormat: format(page),
              margin: pw.EdgeInsets.zero,
              build: (_) => pw.Image(raster, fit: pw.BoxFit.fill),
            ),
          );
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    }
    final bytes = await document.save();
    return Printing.layoutPdf(
      name: name,
      format: format(pages.first),
      dynamicLayout: false,
      onLayout: (_) async => bytes,
    );
  }
}
