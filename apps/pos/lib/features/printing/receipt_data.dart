import 'dart:convert';

import '../../core/bill_information.dart';
import '../../core/sale_reference.dart';
import '../../core/sale_types.dart';
import '../../core/pos_api.dart';
import '../../core/pricing.dart' show displayDiscountPercent;
import '../../core/register_database.dart';
import 'receipt_template.dart';
export '../../core/sale_item_grouping.dart' show ticketModifierText;

String ticketPortionName(String? name) {
  final label = name?.trim() ?? '';
  return const {'normal', 'unit'}.contains(label.toLowerCase()) ? '' : label;
}


/// Immutable completed-action data. Never reads the live cart while printing.
class ReceiptData {
  ReceiptData(Json value) : value = jsonObject(jsonDecode(jsonEncode(value)));
  final Json value;
  Json get sale => jsonObject(value['sale']);
  String get id => sale['id'] as String;
  String get status => sale['status'] as String;
  String get currency => sale['currency'] as String;
  String get exchangeRate => sale['secondary_exchange_rate'].toString();

  List<Json> discountLines({
    required String productLabel,
    required String billLabel,
  }) {
    final snapshot = sale;
    final total = snapshot['discount_minor'] as int? ?? 0;
    final discount = snapshot['bill_discount'];
    final rate = discount is Map ? discount['percent_bps'] : null;
    final billAmount = switch (snapshot['bill_discount_amount_minor']) {
      final int amount => amount,
      _ when discount is Map => total - jsonRows(value['products']).fold<int>(
          0, (sum, row) => sum + (row['discount_minor'] as int? ?? 0),
        ),
      _ => 0,
    };
    final productAmount = total - billAmount;
    return [
      if (productAmount != 0) {'label': productLabel, 'amount_minor': productAmount},
      if (billAmount != 0)
        {
          'label': rate is int && rate > 0 && rate <= 10000
              ? '$billLabel (${displayDiscountPercent(rate)})'
              : billLabel,
          'amount_minor': billAmount,
        },
    ];
  }

  List<Json> get taxLines {
    final snapshot = sale;
    final rule = snapshot['tax_rule'] as Map?;
    final legacyRate = (snapshot['tax_rate_bps'] as num? ?? 0) / 100;
    final total = snapshot['tax_minor'] as int? ?? 0;
    final mode = rule?['tax_mode'] ?? snapshot['tax_mode'];
    final rows = <Json>[];
    for (var i = 1; i <= 3; i++) {
      final rate =
          rule?['tax_${i}_rate'] as num? ??
          (rule == null && i == 1 ? legacyRate : 0);
      final amount = snapshot['tax_${i}_amount'] as int? ?? 0;
      if (amount == 0 && (mode == 'disabled' || rate <= 0)) continue;
      final name = (rule?['tax_${i}_name'] as String?)?.trim();
      final label = name != null && name.isNotEmpty
          ? name
          : rule == null
          ? 'Tax'
          : 'Tax $i';
      final percent = rate == rate.truncate()
          ? rate.truncate().toString()
          : rate.toString();
      rows.add({
        'label': rate > 0 ? '$label - $percent%' : label,
        'amount_minor': amount,
      });
    }
    // Older snapshots may have only the charged tax, without component amounts.
    if (total != 0 && rows.every((row) => row['amount_minor'] == 0)) {
      return [
        {
          'label': rows.length == 1 ? rows.single['label'] : 'Unitemized tax',
          'amount_minor': total,
        },
      ];
    }
    return rows;
  }

  String get jobKey =>
      '$id:$status:${sale['revision'] ?? sale['register_command_id'] ?? sale['settled_at']}';

  factory ReceiptData.serverPaid(Json sale, Json context) => ReceiptData._build({
    ...sale,
    'products': sale['lines'],
    'print_voided_lines': sale['voided_lines'],
  }, context);

  factory ReceiptData.completed(LocalSale sale, Json context) {
    final request = jsonObjectFromString(sale.request);
    final draft = jsonObject(request['draft'] ?? {});
    final settlement = sale.settlement == null
        ? null
        : jsonObjectFromString(sale.settlement!);
    final receipt = request['receipt'] as Map?;
    return ReceiptData._build({
      ...draft,
      ...request,
      'sale_type': request['sale_type'] ?? draft['sale_type'] ?? settlement?['sale_type'],
      'delivery_company': request['delivery_company'] ?? draft['delivery_company'] ?? settlement?['delivery_company'],
      'sale_type_name': receipt?['sale_type_name'] ?? request['sale_type_name'] ?? settlement?['sale_type_name'],
      'delivery_company_name': receipt?['delivery_company_name'] ?? request['delivery_company_name'] ?? settlement?['delivery_company_name'],
      'document_number': settlement?['document_number'] ?? request['document_number'] ?? draft['document_number'],
      'id': sale.id,
      'profile_id': sale.profileId,
      'created_by': request['created_by'] ?? settlement?['created_by'],
      'created_by_name': billPersonName([
        request['created_by_name'],
        receipt?['created_by_name'],
        settlement?['created_by_name'],
      ]),
      'closed_by_name': billPersonName([
        request['closed_by_name'],
        receipt?['closed_by_name'],
        settlement?['closed_by_name'],
      ]),
      'settled_by': sale.operatorId,
      'settled_at':
          request['settled_at'] ?? sale.createdAt.toUtc().toIso8601String(),
      'status': 'paid',
      'currency': sale.currency,
      'total_minor': sale.total,
      'products': request['quote'] ?? [],
    }, context);
  }

  factory ReceiptData.requested(HeldBill bill, Json context, {required String? operatorName}) {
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
    }, context, requestingOperatorName: operatorName);
  }

  factory ReceiptData._build(Json saved, Json context, {String? requestingOperatorName}) {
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
      if (saved['status'] == 'paid')
        'created_at': saved['created_at'] ?? saved['settled_at'],
      'tip_minor': saved['tip_minor'] ?? 0,
      'secondary_exchange_rate':
          saved['exchange_rate'] ?? saved['secondary_exchange_rate'],
      'subtotal_minor': totals['subtotal_minor'] ?? sum('subtotal_minor'),
      'discount_minor': totals['discount_minor'] ?? saved['discount_minor'] ??
          (sum('discount_minor') + (saved['bill_discount_amount_minor'] as int? ?? 0)),
      for (final key in [
        'tax_minor',
        'tax_1_amount',
        'tax_2_amount',
        'tax_3_amount',
      ])
        key: totals[key] ?? saved[key] ?? sum(key),
      'receipt': receipt,
    };
    final choices = ProfileSaleTypes(context);
    final type = sale['sale_type'] as String?;
    final company = sale['delivery_company'] as String?;
    if (type != null) sale['sale_type_name'] ??= choices.typeName(type);
    sale['delivery_company_name'] = type == 'delivery'
        ? sale['delivery_company_name'] ?? (company == null ? null : choices.findCompanyName(company))
        : null;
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
    final closedBy = billPersonName([saved['closed_by_name'], receipt['closed_by_name']]);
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
        'number': displaySaleReference(saved['id'] as String, sale['document_number']),
        'table': sale['table_code'] ?? receipt['table_label'] ?? '',
        'cashier': closedBy ?? billCreatorName(saved) ?? '',
        'closed_by': closedBy ?? billPersonName([requestingOperatorName]),
        'date': sale['settled_at'] ?? sale['updated_at'] ?? sale['created_at'],
        'time_in': saved['created_at'],
        if (sale['status'] == 'paid') 'time_out': sale['settled_at'],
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
