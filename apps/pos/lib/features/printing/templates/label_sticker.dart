import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../../core/pos_api.dart';
import '../../../core/sale_reference.dart';
import '../../sales/sale/cart_line.dart';
import '../receipt_data.dart';
import '../receipt_renderer.dart';
import 'kitchen_order.dart';

class LabelSticker {
  static const sizes = [(40, 30), (50, 30), (50, 40), (60, 40), (80, 50)];
  static const minFontSize = 8, maxFontSize = 24;
  LabelSticker(Json saved)
    : _margins = {
        for (final side in sides)
          if (saved['margin_${side}_mm'] is num)
            side: (saved['margin_${side}_mm'] as num).toDouble(),
      },
      showSaleReference = saved['show_sale_reference'] != false,
      showTableNumber = saved['show_table_number'] == true,
      language = saved['language'] == 'en' ? 'en' : 'km',
      fontSize =
          dimension(saved['font_size_pt'], minFontSize, maxFontSize) ?? 10,
      size = (
        dimension(saved['width'], 20, 200) ?? 50,
        dimension(saved['height'], 10, 300) ?? 40,
      ),
      fields = {
        for (final f in options)
          if ((saved[f.name] ?? (f != KitchenField.code)) == true) f,
      };

  static const options = [
    KitchenField.code,
    KitchenField.portion,
    KitchenField.modifiers,
    KitchenField.note,
    KitchenField.free,
  ];
  static int? dimension(Object? value, int min, int max) {
    final n = int.tryParse(value.toString());
    return n != null && n >= min && n <= max ? n : null;
  }

  final String language;
  final bool showSaleReference, showTableNumber;
  final int fontSize;
  final (int, int) size;
  final Set<KitchenField> fields;
  static const sides = ['top', 'bottom', 'left', 'right'];
  final Map<String, double> _margins;

  int maxMargin(String side) {
    final length = side == 'left' || side == 'right' ? size.$1 : size.$2;
    return math.min(20, (length - 6) ~/ 2);
  }

  double margin(String side) {
    // Leave feed clearance above the reference and sequence on die-cut stock.
    final automatic = side == 'top'
        ? 5.0
        : size.$1 <= 30 || size.$2 <= 20
        ? 1.0
        : 2.0;
    return (_margins[side] ?? automatic).clamp(0, maxMargin(side)).toDouble();
  }

  Json toJson() => {
    'language': language,
    'show_sale_reference': showSaleReference,
    'show_table_number': showTableNumber,
    'font_size_pt': fontSize,
    'width': size.$1,
    'height': size.$2,
    for (final side in _margins.keys) 'margin_${side}_mm': margin(side),
    for (final f in options) f.name: fields.contains(f),
  };

  Json item(CartLine line) =>
      KitchenOrderTemplate(language: language, fields: fields).item(line);

  Iterable<KitchenPage> pages(List<Json> items) =>
      kitchenPages('Quantity', items, sequenceSeparator: '/');

  Future<RenderedReceipt> render(
    KitchenPage page,
    String? id,
    PrinterGeometry geometry, {
    String? saleNumber,
    String? tableNumber,
  }) async {
    final header = [
      if (showSaleReference && id != null) displaySaleReference(id, saleNumber),
      if (showTableNumber && tableNumber?.trim().isNotEmpty == true)
        tableNumber!.trim(),
    ].join(' · ');
    final row = page.items.single;
    final description = (row['description'] as String).split('\n');
    final renderer = ReceiptRenderer();
    geometry.validate(label: true);
    // Margins in the template start at the paper edge. GDI draws from the
    // printable origin, which may already include some or all of a margin.
    final paperRight = geometry.mm(size.$1).round() - geometry.hardwareLeftDots;
    final paperBottom = geometry.mm(size.$2).round() - geometry.hardwareTopDots;
    final width = math.min(geometry.widthDots, paperRight);
    final height = math.min(geometry.maxHeightDots ?? paperBottom, paperBottom);
    final left =
        geometry.leftMarginDots +
        math.max<int>(
          0,
          geometry.mm(margin('left')).round() - geometry.hardwareLeftDots,
        );
    final top = math.max(
      0,
      geometry.mm(margin('top')).round() - geometry.hardwareTopDots,
    );
    final right = math.min(
      width,
      paperRight - geometry.mm(margin('right')).round(),
    );
    final bottom = math.min(
      height,
      paperBottom - geometry.mm(margin('bottom')).round(),
    );
    final contentWidth = right - left;
    final contentHeight = bottom - top;
    if (contentWidth <= 0 || contentHeight <= 0) {
      throw const FormatException('receipt_invalid_printer');
    }
    final contentGeometry = PrinterGeometry(
      dpi: geometry.dpi,
      widthDots: contentWidth,
    );
    Future<RenderedReceipt> layoutAt(double pt) => renderer.render(
      printer: contentGeometry,
      data: ReceiptData({
        'sale': {'id': id, 'status': 'label'},
        'label': {
          'product': description.first,
          'details': description.skip(1).join('\n'),
          'header': header,
          'sequence': page.sequence,
          'fraction': row['quantity'] == 1 ? '' : '× ${row['quantity']}',
        },
      }),
      layout: {
        'version': 1,
        'size_pt': pt,
        'inset_mm': 0,
        'blocks': [
          {
            'widths': [4, 1],
            'columns': [
              [
                if (header.isNotEmpty)
                  {'text': '{{label.header}}', 'fit_width': true}
                else
                  {'text': '{{label.product}}', 'bold': true},
              ],
              [
                {
                  'text': '{{label.sequence}}',
                  'align': 'right',
                  'bold': true,
                  'fit_width': true,
                },
              ],
            ],
          },
          if (header.isNotEmpty) {'text': '{{label.product}}', 'bold': true},
          if (description.length > 1)
            {'text': '{{label.details}}', 'bold': true},
          {'text': '{{label.fraction}}'},
        ],
      },
    );
    var source = await layoutAt(fontSize.toDouble());
    if (source.height > contentHeight) {
      // Reflow at the printable width. Scaling the finished picture would
      // also pull the right-aligned sequence number away from the edge.
      var low = 0.0, high = fontSize.toDouble();
      RenderedReceipt? best;
      for (var i = 0; i < 10; i++) {
        final pt = (low + high) / 2;
        final candidate = await layoutAt(pt);
        if (candidate.height <= contentHeight) {
          best?.dispose();
          best = candidate;
          low = pt;
        } else {
          candidate.dispose();
          high = pt;
        }
      }
      source.dispose();
      source = best ?? await layoutAt(1);
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
    // Many explicit newlines can exceed even the smallest raster font.
    final scale = math.min(1.0, contentHeight / source.height);
    canvas.translate(left.toDouble(), top.toDouble());
    canvas.scale(scale);
    canvas.drawPicture(source.picture);
    final result = RenderedReceipt(recorder.endRecording(), width, height, [
      for (final r in source.records)
        ReceiptPaintRecord(
          r.text,
          ui.Rect.fromLTWH(
            left + r.bounds.left * scale,
            top + r.bounds.top * scale,
            r.bounds.width * scale,
            r.bounds.height * scale,
          ),
          r.sizePt * scale,
          r.bold,
          r.font,
        ),
    ]);
    source.dispose();
    return result;
  }
}
