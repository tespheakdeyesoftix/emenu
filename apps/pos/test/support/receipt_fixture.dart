import 'dart:ui' as ui;

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';
import 'package:emenu_pos/features/printing/receipt_template.dart';

Json receiptLayout({int paper = 80, String font = 'Noto Sans Khmer'}) => {
  'version': 1,
  'paper_mm': paper,
  'font': font,
  'size_pt': 10,
  'currency_format': r'$#,##0.00',
  'date_format': 'DD MMM YYYY HH:mm',
  'blocks': [
    {'logo_mm': 16, 'align': 'center'},
    {
      'text': '{{business.name_km}}',
      'align': 'center',
      'size_pt': 15,
      'bold': true,
    },
    {'text': '{{business.name_en}}', 'align': 'center'},
    {
      'text': 'INVOICE',
      'align': 'center',
      'bold': true,
      'when': {
        'field': 'sale.status',
        'operator': '==',
        'value': 'bill_requested',
      },
    },
    {
      'text': 'RECEIPT',
      'align': 'center',
      'bold': true,
      'when': {'field': 'sale.status', 'operator': '==', 'value': 'paid'},
    },
    {'text': '{{bill.number}} · {{bill.date}}'},
    {
      'columns': [
        [
          {'text': 'Table {{bill.table}}'},
        ],
        [
          {'text': '{{bill.cashier}}', 'align': 'right'},
        ],
      ],
      'widths': [50, 50],
    },
    {'divider': true},
    {
      'items': [
        {'field': 'description', 'label': 'Description', 'width': 54},
        {'field': 'quantity', 'label': 'Qty', 'width': 14},
        {'field': 'amount', 'label': 'Amount', 'width': 32},
      ],
      'header': {
        'underline': true,
        'background': '#eeeeee',
        'color': '#000000',
      },
      'description': [
        {'field': 'name', 'bold': true},
        {'field': 'portion', 'hide_if': 'Normal', 'bold': false},
        {'field': 'modifiers', 'bold': false},
        {'field': 'note', 'prefix': 'Note: ', 'bold': false},
        {'text': 'FREE', 'when': 'is_free', 'inline': true},
      ],
    },
    {'text': 'Subtotal {{sale.subtotal}}', 'align': 'right'},
    {
      'text': 'Discount {{sale.discount}}',
      'align': 'right',
      'when': {'field': 'sale.discount_minor', 'operator': '>', 'value': 0},
    },
    {
      'text': 'Tax {{sale.tax}}',
      'align': 'right',
      'when': {'field': 'sale.tax_minor', 'operator': '>', 'value': 0},
    },
    {'divider': true},
    {'text': '{{sale.total}}', 'bold': true, 'size_pt': 14, 'align': 'right'},
    {
      'payments': [
        {'field': 'payment.payment_type_name', 'label': 'Payment', 'width': 60},
        {'field': 'payment.amount', 'label': 'Paid', 'width': 40},
      ],
      'when': {'field': 'sale.status', 'operator': '==', 'value': 'paid'},
    },
    {
      'columns': [
        [
          {'text': 'Bold', 'bold': true},
        ],
        [
          {'text': 'Regular', 'bold': false},
        ],
      ],
      'widths': [50, 50],
      'bold': true,
    },
    {
      'text': 'សូមអរគុណ!',
      'align': 'center',
      'font': 'Battambang',
      'bold': true,
    },
  ],
};

ReceiptTemplate receiptTemplate({
  Json? layout,
  int requestCopies = 1,
  int closeCopies = 2,
}) => ReceiptTemplate({
  'id': 'khmer',
  'name': 'Khmer receipt',
  'type': 'pos_receipt',
  'enabled': true,
  'is_default': true,
  'request_bill_copies': requestCopies,
  'close_sale_copies': closeCopies,
  'layout': layout ?? receiptLayout(),
});

ReceiptData receiptData({
  String status = 'bill_requested',
  int tax = 50,
  int discount = 25,
}) => ReceiptData({
  'business': {
    'name_km': 'ហាងកាហ្វេអង្គរ',
    'name_en': 'Angkor Café',
    'timezone': 'Asia/Phnom_Penh',
  },
  'bill': {
    'number': 'INV-1042',
    'date': '2026-11-25T07:30:00Z',
    'table': 'A12',
    'cashier': 'Dara',
  },
  'sale': {
    'id': 'receipt-test',
    'revision': 2,
    'status': status,
    'currency': 'USD',
    'secondary_exchange_rate': '4000',
    'subtotal_minor': 500,
    'discount_minor': discount,
    'tax_minor': tax,
    'total_minor': 500 - discount + tax,
  },
  'products': [
    {
      'product_name': 'កាហ្វេទឹកដោះគោ',
      'quantity': 1,
      'portion_name': 'Normal',
      'unit_price_minor': 250,
      'total_minor': 250,
      'is_free': false,
    },
    {
      'product_name': 'កាហ្វេទឹកដោះគោ កាហ្វេទឹកដោះគោ / Iced milk coffee',
      'quantity': 1,
      'portion_name': 'Large',
      'unit_price_minor': 250,
      'total_minor': 250,
      'modifiers': [
        {'label_en': 'Oat milk'},
      ],
      'note': 'Less ice',
    },
    {
      'product_name': 'Complimentary water',
      'quantity': 1,
      'unit_price_minor': 0,
      'total_minor': 0,
      'is_free': true,
    },
  ],
  'payments': [
    if (status == 'paid')
      {
        'payment_type_name': 'Cash USD',
        'currency': 'USD',
        'amount_minor': 500 - discount + tax,
      },
  ],
});

Future<ui.Image> receiptTestLogo() async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawCircle(
    const ui.Offset(50, 50),
    48,
    ui.Paint()..color = const ui.Color(0xff000000),
  );
  canvas.drawRect(
    const ui.Rect.fromLTWH(25, 28, 40, 40),
    ui.Paint()..color = const ui.Color(0xffffffff),
  );
  canvas.drawCircle(
    const ui.Offset(67, 43),
    12,
    ui.Paint()
      ..color = const ui.Color(0xffffffff)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 5,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(100, 100);
  picture.dispose();
  return image;
}
