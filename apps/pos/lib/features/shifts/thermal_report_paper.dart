import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

enum TicketStyle { text, title, section, total, divider }

class TicketLine {
  const TicketLine(this.label, [this.amount, this.style = TicketStyle.text])
    : keepFollowing = 0;
  const TicketLine.title(this.label)
    : amount = null,
      style = TicketStyle.title,
      keepFollowing = 0;
  const TicketLine.section(this.label)
    : amount = null,
      style = TicketStyle.section,
      keepFollowing = 0;
  const TicketLine.groupStart(
    this.label,
    this.amount, {
    required this.keepFollowing,
    this.style = TicketStyle.text,
  });
  const TicketLine.divider()
    : label = '',
      amount = null,
      style = TicketStyle.divider,
      keepFollowing = 0;
  final String label;
  final String? amount;
  final TicketStyle style;
  final int keepFollowing;
  String get semanticsLabel => [label, ?amount].join(' ');

  // Measure and draw with Flutter's text engine so Khmer shapes identically on paper.
  double layout(double width, {Canvas? canvas, double y = 0}) {
    if (style == TicketStyle.divider) {
      canvas?.drawLine(
        Offset(0, y + 5),
        Offset(width, y + 5),
        Paint()..strokeWidth = .8,
      );
      return 10;
    }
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

class TicketTableRow extends TicketLine {
  const TicketTableRow(
    this.cells, {
    required this.widths,
    this.header = false,
    this.rightAligned = const {2},
  }) : super.groupStart('', null, keepFollowing: header ? 1 : 0);

  final List<String> cells;
  final List<double> widths;
  final bool header;
  final Set<int> rightAligned;

  @override
  String get semanticsLabel => cells.join(' | ');

  @override
  double layout(double width, {Canvas? canvas, double y = 0}) {
    assert(cells.length == widths.length && cells.isNotEmpty);
    const gap = 7.0;
    final available = width - gap * (cells.length - 1);
    final totalWeight = widths.fold<double>(0, (sum, weight) => sum + weight);
    final painters = <TextPainter>[];
    var height = 0.0;
    for (final (index, cell) in cells.indexed) {
      final cellWidth = available * widths[index] / totalWeight;
      final painter = TextPainter(
        text: TextSpan(
          text: cell,
          style: TextStyle(
            fontFamily: 'Noto Sans Khmer',
            fontSize: 11,
            height: 1.36,
            fontWeight: header ? FontWeight.w700 : FontWeight.w500,
            color: Colors.black,
          ),
        ),
        textAlign: rightAligned.contains(index)
            ? TextAlign.right
            : TextAlign.left,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: cellWidth, maxWidth: cellWidth);
      painters.add(painter);
      height = math.max(height, painter.height);
    }
    var x = 0.0;
    for (final painter in painters) {
      if (canvas != null) painter.paint(canvas, Offset(x, y + 4));
      x += painter.width + gap;
      painter.dispose();
    }
    final rowHeight = height + 9;
    canvas?.drawLine(
      Offset(0, y + rowHeight - 1),
      Offset(width, y + rowHeight - 1),
      Paint()..strokeWidth = header ? .8 : .35,
    );
    return rowHeight;
  }
}

class ThermalReportPage extends CustomPainter {
  ThermalReportPage._(this.height, this.lines, {this.repeatedHeader = false});
  final bool repeatedHeader;
  final double height;
  final List<TicketLine> lines;
  static const _paperWidthMm = 80.0;
  static const _unitsPerMm = 4.0;
  static const _width = _paperWidthMm * _unitsPerMm;
  static const paperWidth = _width;
  static const margin = 14.0;

  static List<ThermalReportPage> paginate(List<TicketLine> lines) {
    const inner = _width - 2 * margin;
    final pages = <ThermalReportPage>[];
    var batch = <TicketLine>[];
    var height = margin * 2;
    var repeatedHeader = false;
    TicketTableRow? tableHeader;
    for (final (index, line) in lines.indexed) {
      if (line is TicketTableRow) {
        if (line.header) tableHeader = line;
      } else {
        tableHeader = null;
      }
      final lineHeight = line.layout(inner);
      var keepThrough = index + line.keepFollowing;
      var next = 0.0;
      if (line.style == TicketStyle.section) {
        for (var following = index + 1; following < lines.length; following++) {
          keepThrough = following + lines[following].keepFollowing;
          if (lines[following].style != TicketStyle.divider) break;
        }
      }
      for (
        var following = index + 1;
        following <= keepThrough && following < lines.length;
        following++
      ) {
        next += lines[following].layout(inner);
      }
      // Bound raster memory on long days and keep section headings with their first row.
      if (batch.isNotEmpty && height + lineHeight + next > 960) {
        pages.add(
          ThermalReportPage._(
            height.ceilToDouble(),
            batch,
            repeatedHeader: repeatedHeader,
          ),
        );
        batch = [];
        repeatedHeader = false;
        height = margin * 2;
        if (line is TicketTableRow && !line.header && tableHeader != null) {
          batch.add(tableHeader);
          repeatedHeader = true;
          height += tableHeader.layout(inner);
        }
      }
      batch.add(line);
      height += lineHeight;
    }
    if (batch.isNotEmpty) {
      pages.add(
        ThermalReportPage._(
          height.ceilToDouble(),
          batch,
          repeatedHeader: repeatedHeader,
        ),
      );
    }
    return pages;
  }

  /// Pagination repeats the same table header on subsequent preview pages.
  /// A continuous paper roll needs that header only once.
  static ThermalReportPage roll(List<ThermalReportPage> pages) {
    final lines = [
      for (final page in pages) ...page.lines.skip(page.repeatedHeader ? 1 : 0),
    ];
    final height = lines.fold<double>(
      2 * margin,
      (height, line) => height + line.layout(_width - 2 * margin),
    );
    return ThermalReportPage._(height.ceilToDouble(), lines);
  }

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
    label: lines
        .map((line) => line.semanticsLabel)
        .where((label) => label.isNotEmpty)
        .join('\n'),
    child: FittedBox(
      fit: BoxFit.fitWidth,
      child: CustomPaint(size: Size(_width, height), painter: this),
    ),
  );

  static Future<bool> printPages(
    List<ThermalReportPage> pages,
    String name, {
    bool systemPaper = false,
  }) async {
    final document = pw.Document();
    PdfPageFormat format(ThermalReportPage page) => systemPaper
        ? PdfPageFormat.a4
        : PdfPageFormat(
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
              margin: systemPaper
                  ? pw.EdgeInsets.all(12 * PdfPageFormat.mm)
                  : pw.EdgeInsets.zero,
              build: (_) => systemPaper
                  ? pw.Align(
                      alignment: pw.Alignment.topCenter,
                      child: pw.Image(
                        raster,
                        width: _paperWidthMm * PdfPageFormat.mm,
                        height: page.height / _unitsPerMm * PdfPageFormat.mm,
                      ),
                    )
                  : pw.Image(raster, fit: pw.BoxFit.fill),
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
