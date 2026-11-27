import '../../../core/pos_api.dart';
import '../receipt_data.dart';
import '../receipt_bill_info.dart';
import '../receipt_template.dart';

enum PosReceiptDesign {
  classic('pos_receipt', 'receipt_classic');

  const PosReceiptDesign(this.id, this.label);
  final String id, label;
}

enum ReceiptItemColumn {
  number('product.line_number', 'No', 7),
  description('description', 'បរិយាយ', 35),
  quantity('quantity', 'Qty', 10),
  price('price', 'Price', 15),
  discount('discount', 'Disc.', 15),
  amount('amount', 'Amount', 18);

  const ReceiptItemColumn(this.field, this.heading, this.defaultWidth);
  final String field, heading;
  final int defaultWidth;
  bool get optional => this == number || this == discount;
}

enum ReceiptItemDetail { code, modifiers, note, free }

enum ReceiptTableFont {
  notoKhmer('noto_khmer', 'Noto Sans Khmer'),
  battambang('battambang', 'Battambang'),
  khMuol('kh_muol', 'Kh Muol');

  const ReceiptTableFont(this.id, this.label);
  final String id, label;

  static ReceiptTableFont read(Object? id) =>
      values.where((font) => font.id == id).firstOrNull ?? notoKhmer;
}

class ReceiptItemSettings {
  const ReceiptItemSettings({
    this.widths = const {},
    this.hiddenColumns = const {},
    this.hiddenDetails = const {},
    this.headerBackground = false,
    this.headerBorderTop = true,
    this.headerBorderBottom = true,
    this.headerFont = ReceiptTableFont.notoKhmer,
    this.itemFont = ReceiptTableFont.notoKhmer,
    this.headerSizePt,
    this.itemSizePt,
  });

  final Map<ReceiptItemColumn, int> widths;
  final Set<ReceiptItemColumn> hiddenColumns;
  final Set<ReceiptItemDetail> hiddenDetails;
  final bool headerBackground, headerBorderTop, headerBorderBottom;
  final ReceiptTableFont headerFont, itemFont;
  final int? headerSizePt, itemSizePt;
  static const minWidth = 5, maxWidth = 60;
  static const minSizePt = 6, maxSizePt = 18;

  int width(ReceiptItemColumn column) => widths[column] ?? column.defaultWidth;
  Iterable<ReceiptItemColumn> get columns => ReceiptItemColumn.values.where(
    (column) => !column.optional || !hiddenColumns.contains(column),
  );

  factory ReceiptItemSettings.fromJson(Object? saved) {
    if (saved is! Map) return const ReceiptItemSettings();
    final widths = saved['widths'];
    final columns = saved['hidden_columns'];
    final details = saved['hidden_details'];
    int? size(Object? value) =>
        value is int && value >= minSizePt && value <= maxSizePt ? value : null;
    return ReceiptItemSettings(
      headerBackground: saved['header_background'] == true,
      headerBorderTop: saved['header_border_top'] != false,
      headerBorderBottom: saved['header_border_bottom'] != false,
      headerFont: ReceiptTableFont.read(saved['header_font']),
      itemFont: ReceiptTableFont.read(saved['item_font']),
      headerSizePt: size(saved['header_size_pt']),
      itemSizePt: size(saved['item_size_pt']),
      widths: {
        if (widths is Map)
          for (final column in ReceiptItemColumn.values)
            if (widths[column.name] case final int n
                when n >= minWidth && n <= maxWidth)
              column: n,
      },
      hiddenColumns: {
        for (final column in ReceiptItemColumn.values)
          if (column.optional &&
              columns is List &&
              columns.contains(column.name))
            column,
      },
      hiddenDetails: {
        for (final detail in ReceiptItemDetail.values)
          if (details is List && details.contains(detail.name)) detail,
      },
    );
  }

  Json toJson() => {
    'header_background': headerBackground,
    'header_border_top': headerBorderTop,
    'header_border_bottom': headerBorderBottom,
    'header_font': headerFont.id,
    'item_font': itemFont.id,
    'header_size_pt': headerSizePt,
    'item_size_pt': itemSizePt,
    'widths': {for (final c in ReceiptItemColumn.values) c.name: width(c)},
    'hidden_columns': [
      for (final c in ReceiptItemColumn.values)
        if (c.optional && hiddenColumns.contains(c)) c.name,
    ],
    'hidden_details': [
      for (final d in ReceiptItemDetail.values)
        if (hiddenDetails.contains(d)) d.name,
    ],
  };
}

class PosReceiptSettings {
  const PosReceiptSettings({
    this.design = PosReceiptDesign.classic,
    this.paperMm = 80,
    this.headerFont = 'noto_khmer',
    this.khmerSizePt,
    this.nameKm = '',
    this.nameEn = '',
    this.showLogo = true,
    this.logoPng,
    this.logoPosition = 'top',
    this.address = '',
    this.phone = '',
    this.vatin = '',
    this.items = const ReceiptItemSettings(),
    this.billInfo = const ReceiptBillInfo(),
    this.footer = 'សូមអរគុណ!',
    this.requestCopies = 1,
    this.paidCopies = 1,
  });

  final PosReceiptDesign design;
  final int paperMm, requestCopies, paidCopies;
  final String headerFont,
      nameKm,
      nameEn,
      logoPosition,
      address,
      phone,
      vatin,
      footer;
  final int? khmerSizePt;
  final bool showLogo;
  final String? logoPng;
  final ReceiptItemSettings items;
  final ReceiptBillInfo billInfo;
  static const minSizePt = 8, maxSizePt = 30;

  factory PosReceiptSettings.fromConfig(Json config) {
    final saved = config['pos_receipt'];
    if (saved is! Map) return const PosReceiptSettings();
    final design = PosReceiptDesign.values
        .where((d) => d.id == saved['template_id'])
        .firstOrNull;
    if (design == null) return const PosReceiptSettings();
    int copies(String key) => switch (saved[key]) {
      final int n when n >= 1 && n <= 10 => n,
      _ => 1,
    };
    final legacy = (saved['heading'] as String? ?? '').trim();
    final hasNames =
        saved.containsKey('business_name_km') ||
        saved.containsKey('business_name_en');
    final legacyIsKhmer = RegExp(r'[\u1780-\u17ff]').hasMatch(legacy);
    final size = saved['khmer_size_pt'];
    return PosReceiptSettings(
      design: design,
      paperMm: saved['paper_mm'] == 58 ? 58 : 80,
      headerFont: saved['header_font'] == 'kh_muol' ? 'kh_muol' : 'noto_khmer',
      nameKm:
          saved['business_name_km'] as String? ??
          (!hasNames && legacyIsKhmer ? legacy : ''),
      nameEn:
          saved['business_name_en'] as String? ??
          (!hasNames && !legacyIsKhmer ? legacy : ''),
      khmerSizePt: size is int && size >= minSizePt && size <= maxSizePt
          ? size
          : null,
      showLogo: saved['show_logo'] != false,
      logoPng: saved['logo_png'] as String?,
      logoPosition: saved['logo_position'] == 'left' ? 'left' : 'top',
      address: saved['address'] as String? ?? '',
      phone: saved['phone'] as String? ?? '',
      vatin: saved['vatin'] as String? ?? '',
      items: ReceiptItemSettings.fromJson(saved['items']),
      billInfo: ReceiptBillInfo.fromJson(saved['bill_info']),
      footer: saved['footer'] is String
          ? saved['footer']
          : const PosReceiptSettings().footer,
      requestCopies: copies('request_bill_copies'),
      paidCopies: copies('close_sale_copies'),
    );
  }

  Json toJson() => {
    'template_id': design.id,
    'paper_mm': paperMm,
    'header_font': headerFont,
    'heading': nameKm.trim().isNotEmpty ? nameKm.trim() : nameEn.trim(),
    'business_name_km': nameKm.trim(),
    'business_name_en': nameEn.trim(),
    'khmer_size_pt': khmerSizePt,
    'show_logo': showLogo,
    'logo_png': logoPng,
    'logo_position': logoPosition,
    'address': address.trim(),
    'phone': phone.trim(),
    'vatin': vatin.trim(),
    'items': items.toJson(),
    'bill_info': billInfo.toJson(),
    'footer': footer.trim(),
    'request_bill_copies': requestCopies,
    'close_sale_copies': paidCopies,
  };

  ReceiptTemplate get template => switch (design) {
    PosReceiptDesign.classic => _classic(),
  };

  ReceiptTemplate _classic() {
    final wide = paperMm == 80;
    final fallback = nameKm.trim().isEmpty && nameEn.trim().isEmpty;
    final names = [
      if (nameKm.trim().isNotEmpty || fallback)
        {
          'text': fallback ? '{{business.name}}' : '{{business.receipt_km}}',
          'font': headerFont == 'kh_muol' ? 'Kh Muol' : 'Noto Sans Khmer',
          'size_pt': khmerSizePt ?? (wide ? 15 : 13),
          'bold': headerFont != 'kh_muol',
        },
      if (nameEn.trim().isNotEmpty)
        {
          'text': '{{business.receipt_en}}',
          'size_pt': wide ? 12 : 10,
          'bold': true,
        },
    ];
    final leftLogo = showLogo && logoPosition == 'left';
    Json amountRow(
      String label,
      String field, {
      bool total = false,
      bool optional = false,
    }) => {
      if (optional) 'when_present': field,
      'bold': total,
      if (total) 'size_pt': wide ? 13 : 11,
      'columns': [
        [
          {'text': label},
        ],
        [
          {'text': '{{$field}}', 'align': 'right'},
        ],
      ],
      'widths': [1, 1],
    };
    return ReceiptTemplate({
      'id': design.id,
      'name': 'Classic thermal receipt',
      ...toJson(),
      'layout': {
        'version': 1,
        'paper_mm': paperMm,
        'size_pt': wide ? 9 : 8,
        'business': {
          'receipt_km': nameKm.trim(),
          'receipt_en': nameEn.trim(),
          'receipt_address': address.trim(),
          'receipt_phone': phone.trim(),
          'receipt_vatin': vatin.trim(),
          'receipt_footer': footer.trim(),
        },
        'blocks': [
          if (showLogo)
            {
              'logo_mm': wide ? 14 : 11,
              'max_height_mm': wide ? 14 : 11,
              if (!leftLogo) 'gap_after_mm': 1.5,
              'align': 'center',
              if (leftLogo) 'beside': names,
            },
          if (!leftLogo)
            for (final name in names) {...name, 'align': 'center'},
          if (address.trim().isNotEmpty)
            {'text': '{{business.receipt_address}}', 'align': 'center'},
          if (phone.trim().isNotEmpty)
            {'text': 'Tel: {{business.receipt_phone}}', 'align': 'center'},
          if (vatin.trim().isNotEmpty)
            {'text': 'VATIN: {{business.receipt_vatin}}', 'align': 'center'},
          for (final paid in [false, true])
            {
              'text': paid
                  ? 'បង្កាន់ដៃ · Paid receipt'
                  : 'វិក្កយបត្រ · Request bill',
              'when': {
                'field': 'sale.status',
                'operator': '==',
                'value': paid ? 'paid' : 'bill_requested',
              },
              'align': 'center',
              'bold': true,
            },
          {'divider': true},
          ...billInfo.blocks,
          if (items.headerBorderTop) {'divider': true},
          {
            'items': [
              for (final column in items.columns)
                {
                  'field': column.field,
                  'label': !wide && column == ReceiptItemColumn.amount
                      ? 'Amt'
                      : column.heading,
                  'width': items.width(column),
                },
            ],
            'column_gap_pt': 1.5,
            'fit_numeric_cells': true,
            'font': items.itemFont.label,
            'size_pt': items.itemSizePt ?? (wide ? 8.5 : 7.5),
            'header': {
              'font': items.headerFont.label,
              'bold': items.headerFont != ReceiptTableFont.khMuol,
              'size_pt': items.headerSizePt ?? (wide ? 8 : 7),
              'underline': items.headerBorderBottom,
              if (items.headerBackground) ...{
                'background': '#000000',
                'color': '#ffffff',
                'inset_pt': 2,
                'border_gap_pt': 1.5,
              },
            },
            'description': [
              if (!items.hiddenDetails.contains(ReceiptItemDetail.code))
                {'field': 'code', 'inline': true},
              {'field': 'name', 'inline': true},
              {'field': 'portion', 'hide_if': 'Normal', 'prefix': '· '},
              if (!items.hiddenDetails.contains(ReceiptItemDetail.modifiers))
                {'field': 'modifiers', 'prefix': '+ '},
              if (!items.hiddenDetails.contains(ReceiptItemDetail.note))
                {'field': 'note', 'prefix': '· '},
              if (!items.hiddenDetails.contains(ReceiptItemDetail.free))
                {'text': 'Free', 'when': 'is_free', 'bold': true},
            ],
          },
          {'divider': true},
          amountRow('Subtotal', 'sale.subtotal'),
          amountRow('Discount', 'sale.discount', optional: true),
          amountRow('Tax', 'sale.tax', optional: true),
          amountRow('Tip', 'sale.tip', optional: true),
          amountRow('សរុប / Total', 'sale.payable', total: true),
          {
            'each': 'payments',
            'blocks': [
              for (final change in [false, true])
                {
                  ...amountRow(
                    change
                        ? 'Change · {{payment.payment_type_name}}'
                        : '{{payment.payment_type_name}}',
                    'payment.amount',
                  ),
                  'when': {
                    'field': 'payment.entry_type',
                    'operator': change ? '==' : '!=',
                    'value': 'change',
                  },
                },
            ],
          },
          if (footer.trim().isNotEmpty) ...[
            {'divider': true},
            {'text': '{{business.receipt_footer}}', 'align': 'center'},
          ],
        ],
      },
    });
  }

  static ReceiptData sample(Json context, ReceiptPrintEvent event) {
    final paid = event == ReceiptPrintEvent.closeSale;
    final business = jsonObject(context['business'] ?? {});
    final khr = business['currency'] == 'KHR';
    int minor(int cents) => khr ? cents * 40 : cents;
    return ReceiptData({
      'business': {'name': 'ហាងនំប៉័ង', ...business},
      'bill': {
        'number': 'SAMPLE · POS-PRINT-TEST',
        'date': DateTime.now().toUtc().toIso8601String(),
        'table': 'A01',
        'cashier': 'Dara',
      },
      'sale': {
        'id': 'POS-PRINT-TEST',
        'customer_name': 'Walk-in',
        'guest_cover': 2,
        'note': 'Birthday table',
        'tip_minor': 0,
        'status': paid ? 'paid' : 'bill_requested',
        'currency': khr ? 'KHR' : 'USD',
        'subtotal_minor': minor(800),
        'discount_minor': minor(50),
        'tax_minor': minor(75),
        'total_minor': minor(825),
        'payable_minor': minor(825),
      },
      'products': [
        {
          'line_number': 1,
          'product_code': 'C01',
          'product_name': 'កាហ្វេទឹកដោះគោ',
          'portion_name': 'Large',
          'modifiers': [
            {'label_en': 'Oat milk'},
          ],
          'note': 'Less ice',
          'quantity': 2,
          'unit_price_minor': minor(275),
          'discount_minor': minor(50),
          'total_minor': minor(500),
        },
        {
          'line_number': 2,
          'product_code': 'B02',
          'product_name': 'Butter croissant',
          'quantity': 1,
          'unit_price_minor': minor(250),
          'total_minor': minor(250),
        },
        {
          'line_number': 3,
          'product_code': 'T01',
          'product_name': 'Tea',
          'is_free': true,
          'quantity': 1,
          'unit_price_minor': 0,
          'total_minor': 0,
        },
      ],
      'payments': [
        if (paid)
          {
            'payment_type_name': 'Cash',
            'entry_type': 'tender',
            'amount_minor': minor(825),
          },
      ],
    });
  }
}
