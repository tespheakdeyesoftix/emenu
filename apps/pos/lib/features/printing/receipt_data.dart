import 'dart:convert';

import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import 'receipt_template.dart';

/// Immutable completed-action data. Never reads the live cart while printing.
class ReceiptData {
  ReceiptData(Json value) : value = jsonObject(jsonDecode(jsonEncode(value)));
  final Json value;
  Json get sale => jsonObject(value['sale']);
  String get id => sale['id'] as String;
  String get status => sale['status'] as String;
  String get currency => sale['currency'] as String;
  String get exchangeRate => sale['secondary_exchange_rate'].toString();
  String get jobKey =>
      '$id:$status:${sale['revision'] ?? sale['register_command_id'] ?? sale['settled_at']}';

  factory ReceiptData.completed(LocalSale sale, Json context) {
    final request = jsonObjectFromString(sale.request);
    final draft = jsonObject(request['draft'] ?? {});
    return ReceiptData._build({
      ...draft,
      ...request,
      'id': sale.id,
      'profile_id': sale.profileId,
      'created_by': sale.operatorId,
      'settled_by': sale.operatorId,
      'created_at':
          request['created_at'] ?? sale.createdAt.toUtc().toIso8601String(),
      'settled_at': sale.createdAt.toUtc().toIso8601String(),
      'status': 'paid',
      'currency': sale.currency,
      'total_minor': sale.total,
      'products': request['quote'] ?? [],
    }, context);
  }

  factory ReceiptData.requested(HeldBill bill, Json context) {
    final saved = jsonObjectFromString(bill.payload);
    if (saved['status'] != 'bill_requested') {
      throw const FormatException('receipt_snapshot_unavailable');
    }
    return ReceiptData._build({
      ...saved,
      'id': bill.id,
      'revision': bill.revision,
      'profile_id': bill.profileId,
      'updated_at': bill.updatedAt.toUtc().toIso8601String(),
      'products': saved['print_lines'] ?? [],
    }, context);
  }

  factory ReceiptData._build(Json saved, Json context) {
    final receipt = jsonObject(saved['receipt'] ?? {});
    final products = [
      for (final (index, row) in jsonRows(saved['products']).indexed)
        {
          ...row,
          'product_name':
              row['product_name'] ??
              row['name_km'] ??
              row['name_en'] ??
              row['product_code'] ??
              row['product_id'],
          'sale_id': saved['id'],
          'line_number': index + 1,
          'modifiers_json': jsonEncode(row['modifiers'] ?? []),
        },
    ];
    final totals = jsonObject(saved['bill_totals'] ?? {});
    int sum(String field) => products.fold<int>(
      0,
      (sum, row) => sum + ((row[field] as num?)?.round() ?? 0),
    );
    final sale = <String, dynamic>{
      ...receipt,
      ...saved,
      ...totals,
      'tip_minor': saved['tip_minor'] ?? 0,
      'secondary_exchange_rate':
          saved['exchange_rate'] ?? saved['secondary_exchange_rate'],
      'subtotal_minor': totals['subtotal_minor'] ?? sum('subtotal_minor'),
      'discount_minor': totals['discount_minor'] ?? sum('discount_minor'),
      'tax_minor': totals['tax_minor'] ?? sum('tax_minor'),
      'tax_1_amount': totals['tax_1_amount'] ?? sum('tax_1_amount'),
      'tax_2_amount': totals['tax_2_amount'] ?? sum('tax_2_amount'),
      'tax_3_amount': totals['tax_3_amount'] ?? sum('tax_3_amount'),
      'receipt': receipt,
    };
    sale['total_tax_amount'] = sale['tax_minor'];
    sale['payable_minor'] =
        (sale['total_minor'] as int) + (sale['tip_minor'] as int);
    sale['total_amount'] = sale['total_minor'];
    for (final field in ['receipt', 'tax_rule', 'bill_discount']) {
      sale['${field}_json'] = jsonEncode(sale[field]);
    }
    final config = jsonObject((context['profile'] as Map?)?['config'] ?? {});
    final business = jsonObject(context['business'] ?? {});
    final names = receipt['payment_type_names'] as Map? ?? {};
    return ReceiptData({
      ...context,
      'business': business,
      'assets': config['assets'] ?? {},
      'sale': sale,
      'products': products,
      'voided_products': saved['print_voided_lines'] ?? [],
      'payments': [
        for (final row in jsonRows(saved['payments']))
          {
            ...row,
            'entry_type': row['entry_type'] ?? 'tender',
            'payment_type_name':
                row['payment_type_name'] ??
                names[row['payment_type_id']] ??
                row['payment_type_id'],
          },
      ],
      'bill': {
        'number': sale['document_number'] ?? saved['id'],
        'table': sale['table_code'] ?? receipt['table_label'] ?? '',
        'cashier':
            receipt['operator_name'] ??
            (context['operator'] as Map?)?['name'] ??
            '',
        'date': sale['settled_at'] ?? sale['updated_at'] ?? sale['created_at'],
      },
    });
  }

  void validateEvent(ReceiptPrintEvent event) {
    final requiredStatus = event == ReceiptPrintEvent.requestBill
        ? 'bill_requested'
        : 'paid';
    if (status != requiredStatus || jsonRows(value['products']).isEmpty) {
      throw const FormatException('receipt_snapshot_unavailable');
    }
  }
}
