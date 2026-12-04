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
  String defaultHeading(int paperMm) =>
      this == amount && paperMm == 58 ? 'Amt' : heading;
  bool get optional => this == number || this == discount;
}

enum ReceiptItemDetail { code, modifiers, note, free }

enum ReceiptNumberCode { none, barcode, qr }

enum ReceiptSummaryLabel {
  subtotal('Subtotal', 'bill_field_subtotal'),
  discount('Product Discount', 'receipt_item_discount'),
  billDiscount('Bill Discount', 'cart_bill_discount'),
  tip('Tip', 'bill_field_tip'),
  total('សរុប / Total', 'bill_field_total'),
  secondaryTotal('Total', 'receipt_secondary_total'),
  payment('', 'receipt_payment_prefix'),
  change('Change', 'payment_change_due'),
  exchangeRate('Exchange rate', 'receipt_exchange_rate');

  const ReceiptSummaryLabel(this.defaultText, this.settingLabel);
  final String defaultText, settingLabel;
}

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
    this.titles = const {},
    this.hiddenColumns = const {},
    this.hiddenDetails = const {},
    this.headerBackground = false,
    this.headerBorderTop = true,
    this.headerBorderBottom = true,
    this.itemDivider = false,
    this.headerFont = ReceiptTableFont.notoKhmer,
    this.itemFont = ReceiptTableFont.notoKhmer,
    this.headerSizePt,
    this.itemSizePt,
  });

  final Map<ReceiptItemColumn, int> widths;
  final Map<ReceiptItemColumn, String> titles;
  static const maxTitleLength = 40;
  final Set<ReceiptItemColumn> hiddenColumns;
  final Set<ReceiptItemDetail> hiddenDetails;
  final bool headerBackground, headerBorderTop, headerBorderBottom;
  final bool itemDivider;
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
    final titles = saved['titles'];
    final columns = saved['hidden_columns'];
    final details = saved['hidden_details'];
    int? size(Object? value) =>
        value is int && value >= minSizePt && value <= maxSizePt ? value : null;
    return ReceiptItemSettings(
      titles: {
        if (titles is Map)
          for (final c in ReceiptItemColumn.values)
            if (titles[c.name] case final String title
                when title.trim().isNotEmpty)
              c: title.trim(),
      },
      headerBackground: saved['header_background'] == true,
      headerBorderTop: saved['header_border_top'] != false,
      headerBorderBottom: saved['header_border_bottom'] != false,
      itemDivider: saved['item_divider'] == true,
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
    'item_divider': itemDivider,
    'header_font': headerFont.id,
    'item_font': itemFont.id,
    'header_size_pt': headerSizePt,
    'item_size_pt': itemSizePt,
    'widths': {for (final c in ReceiptItemColumn.values) c.name: width(c)},
    'titles': {
      for (final c in ReceiptItemColumn.values) c.name: titles[c]?.trim() ?? '',
    },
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
    this.templateName = '',
    this.productLanguage = 'default',
    this.paperMm = 80,
    this.headerFont = 'noto_khmer',
    this.khmerSizePt,
    this.draftTitle = defaultDraftTitle,
    this.paidTitle = defaultPaidTitle,
    this.titleFont = ReceiptTableFont.notoKhmer,
    this.titleSizePt,
    this.nameKm = '',
    this.nameEn = '',
    this.showBusinessName = true,
    this.showLogo = true,
    this.original = const {},
    this.logoUrl,
    this.logoPosition = 'top',
    this.logoWidthMm,
    this.logoHeightMm,
    this.summaryMarginPercent = 0,
    this.summaryLabels = const {},
    this.showSecondaryTotal = false,
    this.totalDividerTop = false,
    this.totalDividerBottom = false,
    this.showExchangeRate = false,
    this.rateInSecondaryCurrency = true,
    this.showBillNote = false,
    this.receiptNumberCode = ReceiptNumberCode.none,
    this.bankQrUrl,
    this.bankQrWidthMm,
    this.bankQrHeightMm,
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
  final String templateName, productLanguage;

  static List<PosReceiptSettings> templates(Json config) => [
    PosReceiptSettings.fromConfig(config),
    for (final row in jsonRows((config['pos_receipt'] as Map?)?['variants']))
      PosReceiptSettings.fromConfig({'pos_receipt': row}),
  ];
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
  static const defaultDraftTitle = 'ពង្រាង · DRAFT';
  static const defaultPaidTitle = 'បង្កាន់ដៃ · Paid receipt';
  final String draftTitle, paidTitle;
  String get draftHeading =>
      draftTitle.trim().isEmpty ? defaultDraftTitle : draftTitle.trim();
  String get paidHeading =>
      paidTitle.trim().isEmpty ? defaultPaidTitle : paidTitle.trim();
  final ReceiptTableFont titleFont;
  final int? titleSizePt;
  final bool showBusinessName, showLogo;
  final Json original;
  final String? logoUrl;
  final int? logoWidthMm, logoHeightMm;
  final int summaryMarginPercent;
  final Map<ReceiptSummaryLabel, String> summaryLabels;
  final bool showSecondaryTotal, showExchangeRate, rateInSecondaryCurrency;
  final bool totalDividerTop, totalDividerBottom;
  String summaryLabel(ReceiptSummaryLabel field) {
    final label = summaryLabels[field]?.trim() ?? '';
    return label.isEmpty ? field.defaultText : label;
  }

  final bool showBillNote;
  final ReceiptNumberCode receiptNumberCode;
  final String? bankQrUrl;
  final int? bankQrWidthMm, bankQrHeightMm;
  static const maxSummaryMargin = 50;
  static const defaultQrMm = 32;
  static const maxLogoMm = 60;
  static int autoLogoMm(int paperMm) => paperMm == 58 ? 11 : 14;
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
    final titleSize = saved['title_size_pt'];
    int? imageDimension(String key) => switch (saved[key]) {
      final int mm when mm >= 1 && mm <= maxLogoMm => mm,
      _ => null,
    };
    return PosReceiptSettings(
      original: Map<String, dynamic>.from(saved)..remove("variants")..remove("variants_version")..remove("logo_png")..remove("bank_qr_png"),
      templateName: saved['template_name'] as String? ?? '',
      productLanguage: switch (saved['product_language']) { 'en' => 'en', 'km' => 'km', _ => 'default' },
      design: design,
      draftTitle: saved['draft_title'] as String? ?? defaultDraftTitle,
      paidTitle: saved['paid_title'] as String? ?? defaultPaidTitle,
      titleFont: ReceiptTableFont.read(saved['title_font']),
      titleSizePt: titleSize is int && titleSize >= 6 && titleSize <= 30
          ? titleSize
          : null,
      paperMm: saved['paper_mm'] == 58 ? 58 : 80,
      headerFont: saved['header_font'] == 'kh_muol' ? 'kh_muol' : 'noto_khmer',
      nameKm:
          saved['business_name_km'] as String? ??
          (!hasNames && legacyIsKhmer ? legacy : ''),
      nameEn:
          saved['business_name_en'] as String? ??
          (!hasNames && !legacyIsKhmer ? legacy : ''),
      showBusinessName: saved['show_business_name'] != false,
      khmerSizePt: size is int && size >= minSizePt && size <= maxSizePt
          ? size
          : null,
      showLogo: saved['show_logo'] != false,
      logoUrl: saved['logo_url'] as String?,
      logoPosition: saved['logo_position'] == 'left' ? 'left' : 'top',
      logoWidthMm: imageDimension('logo_width_mm'),
      logoHeightMm: imageDimension('logo_height_mm'),
      summaryMarginPercent: switch (saved['summary_margin_percent']) {
        final int value when value >= 0 && value <= maxSummaryMargin => value,
        _ => 0,
      },
      summaryLabels: {
        if (saved['summary_labels'] case final Map labels)
          for (final field in ReceiptSummaryLabel.values)
            if (labels[field.name] case final String label
                when label.trim().isNotEmpty)
              field: label.trim(),
      },
      showSecondaryTotal: saved['show_secondary_total'] == true,
      totalDividerTop: saved['total_divider_top'] == true,
      totalDividerBottom: saved['total_divider_bottom'] == true,
      showExchangeRate: saved['show_exchange_rate'] == true,
      rateInSecondaryCurrency: saved['rate_in_secondary_currency'] != false,
      showBillNote: saved['show_bill_note'] == true,
      receiptNumberCode: ReceiptNumberCode.values
              .where((code) => code.name == saved['receipt_number_code'])
              .firstOrNull ??
          ReceiptNumberCode.none,
      bankQrUrl: saved['bank_qr_url'] as String?,
      bankQrWidthMm: imageDimension('bank_qr_width_mm'),
      bankQrHeightMm: imageDimension('bank_qr_height_mm'),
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
    ...original,
    'template_id': design.id,
    'template_name': templateName.trim(),
    'product_language': productLanguage,
    'paper_mm': paperMm,
    'header_font': headerFont,
    'heading': nameKm.trim().isNotEmpty ? nameKm.trim() : nameEn.trim(),
    'business_name_km': nameKm.trim(),
    'business_name_en': nameEn.trim(),
    'show_business_name': showBusinessName,
    'khmer_size_pt': khmerSizePt,
    'draft_title': draftHeading,
    'paid_title': paidHeading,
    'title_font': titleFont.id,
    'title_size_pt': titleSizePt,
    'show_logo': showLogo,
    'logo_url': logoUrl,
    'logo_position': logoPosition,
    'logo_width_mm': logoWidthMm,
    'logo_height_mm': logoHeightMm,
    'summary_margin_percent': summaryMarginPercent,
    'summary_labels': {
      ...?original['summary_labels'] as Map?,
      for (final field in ReceiptSummaryLabel.values)
        field.name: summaryLabels[field]?.trim() ?? '',
    },
    'show_secondary_total': showSecondaryTotal,
    'total_divider_top': totalDividerTop,
    'total_divider_bottom': totalDividerBottom,
    'show_exchange_rate': showExchangeRate,
    'rate_in_secondary_currency': rateInSecondaryCurrency,
    'show_bill_note': showBillNote,
    'receipt_number_code': receiptNumberCode.name,
    'bank_qr_url': bankQrUrl,
    'bank_qr_width_mm': bankQrWidthMm,
    'bank_qr_height_mm': bankQrHeightMm,
    'address': address.trim(),
    'phone': phone.trim(),
    'vatin': vatin.trim(),
    'items': {...?original['items'] as Map?, ...items.toJson()},
    'bill_info': {...?original['bill_info'] as Map?, ...billInfo.toJson()},
    'footer': footer.trim(),
    'request_bill_copies': requestCopies,
    'close_sale_copies': paidCopies,
  };

  ReceiptTemplate get template => buildTemplate();

  ReceiptTemplate buildTemplate({bool reprint = false}) => switch (design) {
    PosReceiptDesign.classic => _classic(reprint: reprint),
  };

  ReceiptTemplate _classic({required bool reprint}) {
    final wide = paperMm == 80;
    final fallback = nameKm.trim().isEmpty && nameEn.trim().isEmpty;
    final names = [
      if (showBusinessName && (nameKm.trim().isNotEmpty || fallback))
        {
          'text': fallback ? '{{business.name}}' : '{{business.receipt_km}}',
          'font': headerFont == 'kh_muol' ? 'Kh Muol' : 'Noto Sans Khmer',
          'size_pt': khmerSizePt ?? (wide ? 15 : 13),
          'bold': headerFont != 'kh_muol',
        },
      if (showBusinessName && nameEn.trim().isNotEmpty)
        {
          'text': '{{business.receipt_en}}',
          'size_pt': wide ? 12 : 10,
          'bold': true,
        },
    ];
    final leftLogo = showLogo && logoPosition == 'left' && names.isNotEmpty;
    Json amountRow(
      String label,
      String field, {
      bool total = false,
      bool optional = false,
    }) => {
      if (optional) 'when_present': field,
      if (summaryMarginPercent > 0) 'left_inset_percent': summaryMarginPercent,
      'bold': total,
      if (total) 'size_pt': wide ? 13 : 11,
      'summary_amount': field,
      'label': label,
    };
    return ReceiptTemplate({
      'id': design.id,
      'name': 'Classic thermal receipt',
      ...toJson(),
      'layout': {
        'product_language': productLanguage,
        'version': 1,
        'paper_mm': paperMm,
        'size_pt': wide ? 9 : 8,
        'business': {
          for (final field in ReceiptSummaryLabel.values)
            'summary_${field.name}': summaryLabel(field),
          'receipt_km': nameKm.trim(),
          'receipt_en': nameEn.trim(),
          'receipt_address': address.trim(),
          'receipt_phone': phone.trim(),
          'receipt_vatin': vatin.trim(),
          'receipt_footer': footer.trim(),
          'draft_title': reprint ? '$draftHeading - REPRINT' : draftHeading,
          'paid_title': reprint ? '$paidHeading - REPRINT' : paidHeading,
        },
        'blocks': [
          if (showLogo)
            {
              'logo_mm': logoWidthMm ?? autoLogoMm(paperMm),
              'max_height_mm': logoHeightMm ?? autoLogoMm(paperMm),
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
                  ? '{{business.paid_title}}'
                  : '{{business.draft_title}}',
              'font': titleFont.label,
              'use_selected_face': true,
              if (titleSizePt != null) 'size_pt': titleSizePt,
              'when': {
                'field': 'sale.status',
                'operator': '==',
                'value': paid ? 'paid' : 'bill_requested',
              },
              'align': 'center',
              'bold': titleFont != ReceiptTableFont.khMuol,
            },
          {'divider': true},
          ...billInfo.blocks,
          if (items.headerBorderTop) {'divider': true},
          {
            'items': [
              for (final column in items.columns)
                {
                  'field': column.field,
                  'label':
                      items.titles[column] ?? column.defaultHeading(paperMm),
                  if (column == ReceiptItemColumn.number ||
                      column == ReceiptItemColumn.quantity)
                    'align': 'center',
                  if (items.titles.containsKey(column)) 'wrap_heading': true,
                  'width': items.width(column),
                },
            ],
            'column_gap_pt': 1.5,
            'row_padding_pt': 1,
            'group_products': true,
            'item_divider': items.itemDivider,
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
              {'field': 'portion', 'inline': true, 'prefix': '- '},
              if (!items.hiddenDetails.contains(ReceiptItemDetail.free))
                {
                  'text': '- FREE',
                  'when': 'is_free',
                  'inline': true,
                  'bold': true,
                },
              if (!items.hiddenDetails.contains(ReceiptItemDetail.modifiers))
                {'field': 'product.modifier_details'},
              if (!items.hiddenDetails.contains(ReceiptItemDetail.note))
                {'field': 'note', 'prefix': '· '},
              if (items.hiddenColumns.contains(ReceiptItemColumn.discount))
                {
                  'field': 'product.discount_detail',
                  'prefix': items.titles[ReceiptItemColumn.discount] ?? 'discount',
                },
            ],
          },
          {'divider': true},
          amountRow('{{business.summary_subtotal}}', 'sale.subtotal'),
          {
            'each': 'discounts',
            'blocks': [
              amountRow(
                '{{discount_line.label}}',
                'discount_line.amount',
              ),
            ],
          },
          {
            'each': 'taxes',
            'blocks': [amountRow('{{tax.label}}', 'tax.amount')],
          },
          amountRow('{{business.summary_tip}}', 'sale.tip', optional: true),
          amountRow('Currency rounding / ការបង្គត់រូបិយប័ណ្ណ', 'sale.currency_rounding', optional: true),
          if (totalDividerTop) {'divider': true},
          amountRow('{{business.summary_total}}', 'sale.payable', total: true),
          if (showSecondaryTotal)
            amountRow(
              (summaryLabels[ReceiptSummaryLabel.secondaryTotal]?.trim() ?? '').isEmpty
                  ? '{{business.summary_secondaryTotal}} ({{summary.secondary_currency}})'
                  : '{{business.summary_secondaryTotal}}',
              'summary.secondary_total',
              total: true,
              optional: true,
            ),
          if (totalDividerBottom) {'divider': true},
          {
            'each': 'payments',
            'blocks': [
              for (final change in [false, true])
                {
                  ...amountRow(
                    change
                        ? '{{business.summary_change}} · {{payment.payment_type_name}}'
                        : summaryLabel(ReceiptSummaryLabel.payment).isEmpty
                        ? '{{payment.payment_type_name}}'
                        : '{{business.summary_payment}} · {{payment.payment_type_name}}',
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
          if (showExchangeRate)
            amountRow(
              '{{business.summary_exchangeRate}}',
              rateInSecondaryCurrency
                  ? 'summary.rate_in_secondary'
                  : 'summary.rate_in_main',
              optional: true,
            ),
          if (showBillNote)
            {'text': '{{sale.note}}', 'when_present': 'sale.note'},
          if (bankQrUrl != null)
            {
              'image': 'bank_qr',
              'logo_mm': bankQrWidthMm ?? defaultQrMm,
              'max_height_mm': bankQrHeightMm ?? defaultQrMm,
              'align': 'center',
              'gap_after_mm': 3,
            },
          if (footer.trim().isNotEmpty) ...[
            {'divider': true},
            {'text': '{{business.receipt_footer}}', 'align': 'center'},
          ],
          if (receiptNumberCode != ReceiptNumberCode.none)
            {
              'receipt_number_code': receiptNumberCode.name,
              'when': {'field': 'sale.status', 'operator': '==', 'value': 'paid'},
            },
        ],
      },
    });
  }

  static ReceiptData sample(Json context, ReceiptPrintEvent event) {
    final paid = event == ReceiptPrintEvent.closeSale;
    final now = DateTime.now().toUtc();
    final business = jsonObject(context['business'] ?? {});
    final khr = business['currency'] == 'KHR';
    int minor(int cents) => khr ? cents * 40 : cents;
    return ReceiptData({
      'business': {'name': 'ហាងនំប៉័ង', ...business},
      'bill': {
        'number': 'SAMPLE-POS-PRINT-TEST',
        'date': now.toIso8601String(),
        'time_in': now.subtract(const Duration(minutes: 45)).toIso8601String(),
        if (paid) 'time_out': now.toIso8601String(),
        'table': 'A01',
        'cashier': paid ? 'Sokha' : 'Dara',
        'closed_by': paid ? 'Sokha' : 'Dara',
      },
      'sale': {
        'id': 'POS-PRINT-TEST',
        'customer_name': 'Walk-in',
        'sale_type_name': 'Delivery',
        'delivery_company_name': 'Own Delivery',
        'guest_cover': 2,
        'note': 'Birthday table',
        'tip_minor': 0,
        'status': paid ? 'paid' : 'bill_requested',
        'currency': khr ? 'KHR' : 'USD',
        'secondary_exchange_rate':
            business['secondary_exchange_rate'] ?? (khr ? '0.00025' : '4000'),
        'subtotal_minor': minor(800),
        'discount_minor': minor(50),
        'bill_discount': {'amount_minor': minor(25), 'note': 'Voucher'},
        'bill_discount_amount_minor': minor(25),
        'tax_minor': minor(75),
        'tax_rule': {
          'tax_1_name': 'VAT',
          'tax_1_rate': 8,
          'tax_2_name': 'Local tax',
          'tax_2_rate': 2,
        },
        'tax_1_amount': minor(60),
        'tax_2_amount': minor(15),
        'total_minor': minor(825),
        'payable_minor': minor(825),
      },
      'products': [
        {
          'line_number': 1,
          'product_code': 'C01',
          'product_name': 'កាហ្វេទឹកដោះគោ',
          'name_km': 'កាហ្វេទឹកដោះគោ',
          'name_en': 'Milk coffee',
          'portion_name': 'Large',
          'modifiers': [
            {'label_en': 'Oat milk', 'prefix': 'Add'},
          ],
          'note': 'Less ice',
          'quantity': 2,
          'unit_price_minor': minor(275),
          'discount_minor': minor(25),
          'total_minor': minor(525),
        },
        {
          'line_number': 2,
          'product_code': 'B02',
          'product_name': 'Butter croissant',
          'name_en': 'Butter croissant',
          'name_km': 'នំក្រូសង់ប៊ឺ',
          'quantity': 1,
          'unit_price_minor': minor(250),
          'total_minor': minor(250),
        },
        {
          'line_number': 3,
          'product_code': 'T01',
          'product_name': 'Tea',
          'name_en': 'Tea',
          'name_km': 'តែ',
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
