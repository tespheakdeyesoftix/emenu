import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import 'cart_line.dart';

Json editableBillSnapshot(Json bill, Json snapshot, Json operatingContext) {
  final context = jsonObject(snapshot['context']);
  final config = jsonObject(context['profile']['config']);
  final business = jsonObject(context['business']);
  final catalog = jsonObject(snapshot['catalog']);
  final currency = business['currency'];
  final products = {for (final p in jsonRows(catalog['products'])) p['id']: p};
  final receipt = jsonObject(bill['receipt'] ?? {});
  final bookingRouting = jsonObject(receipt['booking_routing'] ?? {});

  // Restore the captured price and order history. Catalog fields supply
  // local translations, images and printer routing for the regular cart.
  Json restoreLine(Json row) {
    final product = products[row['product_id']];
    final portion = jsonRows(product?['portions'])
        .where((p) => p['id'] == row['portion_id'])
        .firstOrNull;
    final modifiers = jsonRows(row['modifiers']);
    final extra = modifiers.fold<int>(
      0,
      (sum, m) => sum + (m['price_minor'] as int),
    );
    final catalogBase = portion?['price_minor'] ?? product?['price_minor'] ?? 0;
    final base = row['is_free'] == true
        ? catalogBase
        : row['base_price_override_minor'] ??
              ((row['unit_price_minor'] as int) - extra);
    final price = {'price_minor': base, 'price_list_id': row['price_list_id']};
    return {
      ...row,
      'product': {
        if (bookingRouting[row['product_id']] case final Map routing)
          ...jsonObject(routing),
        ...?product,
        'id': row['product_id'],
        'name': row['product_name'],
        'code': row['product_code'],
        if (row['require_select_employee'] != null)
          'require_select_employee': row['require_select_employee'] == true ||
              row['require_select_employee'] == 1,
        if (row['unit'] case final String unit) 'unit': unit,
        if (row['allow_discount'] != null)
          'allow_discount':
              row['allow_discount'] == true || row['allow_discount'] == 1,
        ...price,
      },
      'portion': row['portion_id'] == null
          ? null
          : {
              ...?portion,
              'id': row['portion_id'],
              'label': row['portion_name'],
              if (row['unit'] case final String unit) 'unit': unit,
              ...price,
            },
      if (row['status'] == 'void') 'source_line_key': row['line_key'],
      'modifiers': modifiers,
    };
  }

  final quoteConfig = {
    ...config,
    'sale_tax_rule': bill['tax_rule'],
    'default_tax_rule': bill['tax_rule'],
    'default_tax_rule_id': bill['tax_rule']?['id'],
    'legacy_tax': {
      'tax_mode': bill['tax_mode'],
      'tax_rate_bps': bill['tax_rate_bps'],
    },
    'split_rounding_minor': bill['split_rounding_minor'] ?? 0,
  };
  final sale = {...bill}..remove('booking');
  final payload = {
    ...sale,
    'booking_id': ?bill['booking']?['id'],
    'hosted_revision': bill['revision'],
    'table_status': switch (bill['status']) {
      'bill_requested' => 'bill_requested',
      'submitted' => 'occupied',
      _ => 'hold',
    },
    'operating_context': operatingContext,
    'operator_name': bill['created_by_name'],
    'posting_date': receipt['posting_date'],
    'price_list_rule_id': ?receipt['price_list_rule_id'],
    'requested_template_name': ?receipt['requested_template_name'],
    'exchange_rate': bill['secondary_exchange_rate'],
    'quote_context': {
      'profile': {...jsonObject(context['profile']), 'config': quoteConfig},
      'business': {
        ...business,
        'currency': bill['currency'],
        'secondary_exchange_rate': bill['secondary_exchange_rate'],
      },
      'payment_types': context['payment_types'],
    },
    'bill_totals': {
      for (final key in [
        'subtotal_minor',
        'discount_minor',
        'tax_1_amount',
        'tax_2_amount',
        'tax_3_amount',
        'total_tax_amount',
        'tax_minor',
        'total_minor',
      ])
        key: bill[key],
    },
    'print_lines': bill['lines'],
    'print_voided_lines': bill['voided_lines'],
    'lines': jsonRows(bill['lines']).map(restoreLine).toList(),
    'voided_lines': jsonRows(bill['voided_lines']).map(restoreLine).toList(),
  };
  if (bill['currency'] != currency) {
    throw const FormatException('CURRENCY_CHANGED');
  }
  final totals = CartLine.billTotals(
    CartLine.billLines(payload),
    quoteConfig,
    readBillDiscount(bill['bill_discount']),
  );
  if (totals.totals.total != bill['total_minor']) {
    throw const FormatException('PRICE_CHANGED');
  }
  return payload;
}
