import 'dart:convert';
import 'dart:io';

import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/features/printing/receipt_data.dart';

Json htmlReceiptLayout() => jsonObject(
  jsonDecode(
    File('test/fixtures/receipt_html_preview.json').readAsStringSync(),
  ),
);

ReceiptData htmlReceiptData() => ReceiptData({
  'business': {
    'name_km': 'ហាងកាហ្វេអង្គរ',
    'name_en': 'Angkor Café',
    'contact': 'Phnom Penh · 012 000 000',
    'vattin': 'SAMPLE-001',
    'timezone': 'Asia/Phnom_Penh',
  },
  'bill': {
    'number': 'INV-1042',
    'table': 'A12',
    'date': '2026-11-24T07:30:00Z',
    'cashier': 'Dara',
  },
  'sale': {
    'id': 'html-preview',
    'revision': 1,
    'status': 'bill_requested',
    'currency': 'USD',
    'secondary_exchange_rate': '4000',
    'subtotal_minor': 500,
    'tax_minor': 50,
    'discount_minor': 0,
    'total_minor': 550,
  },
  'products': [
    {
      'product_code': 'C01',
      'product_name': 'កាហ្វេទឹកដោះគោ',
      'portion_name': 'Normal',
      'modifiers': [
        {'label_en': 'Oat milk'},
      ],
      'note': 'Less ice',
      'quantity': 2,
      'unit_price_minor': 250,
      'total_minor': 500,
    },
    {
      'product_code': 'T02',
      'product_name': 'តែបៃតង',
      'portion_name': 'Large',
      'quantity': 1,
      'unit_price_minor': 0,
      'total_minor': 0,
    },
  ],
  'payments': [],
});
