import '../../core/pos_api.dart';
import '../../core/pricing.dart';
import '../../core/catalog_prices.dart';
import '../sales/sale/cart_line.dart';
import 'online_order_model.dart';

/// Resolve against the live POS catalog, retaining its kitchen/printer metadata.
/// Never silently drop a missing option or substitute a different product.
CartLine mapOnlineOrderLine(
  OnlineOrder order,
  Json item,
  List<Json> catalog, {
  Json? priceCatalog,
}) {
  final id = item['product_id'];
  final code = item['product_code'];
  final matches = catalog
      .where(
        (p) => id != null ? p['id'] == id : code != null && p['code'] == code,
      )
      .toList();
  if (matches.length != 1) {
    throw FormatException(
      'Product ${item['name']} is unavailable in this POS profile.',
    );
  }
  var product = matches.single;
  final priceList = item['price_list_id'];
  if (priceList is String && priceCatalog != null) {
    if (!hasCatalogPriceList(priceCatalog, priceList) &&
        priceCatalog['normal_price_list_id'] != priceList) {
      throw const FormatException(
        'The online price list is unavailable in this POS profile.',
      );
    }
    product = catalogProductAtPriceList(priceCatalog, product, priceList);
  }
  if (product['is_open_product'] == true) {
    throw const FormatException('Open-price products need manual review.');
  }
  final quantity = item['quantity'];
  if (quantity is! num || !validSaleQuantity(quantity)) {
    throw const FormatException('Invalid online item quantity.');
  }
  var portionId = item['portion_id'];
  if (portionId is String && portionId.trim().isEmpty) portionId = null;
  final portions = jsonRows(product['portions']);
  if (portionId == null) {
    final rawName = item['portion_name']?.toString().trim() ?? '';
    final name = rawName.isEmpty ? 'Normal' : rawName;
    final candidates = portions
        .where(
          (p) =>
              [
                'name',
                'name_en',
                'name_km',
                'name_zh',
                'label',
                'label_en',
                'label_km',
                'label_zh',
              ].any(
                (k) =>
                    p[k]?.toString().trim().toLowerCase() == name.toLowerCase(),
              ),
        )
        .toList();
    // Products without portions use their base price for the Normal serving.
    // A product with portions must resolve a unique Normal catalog entry.
    if (portions.isEmpty && name.toLowerCase() == 'normal') {
      portionId = null;
    } else if (candidates.length == 1) {
      portionId = candidates.single['id'];
    } else {
      throw FormatException('Portion "$name" is unavailable or ambiguous.');
    }
  }
  final options = jsonRows(item['modifiers']);
  if (options.any((m) => m['id'] is! String)) {
    throw const FormatException('An online modifier has no catalog ID.');
  }
  final ids = options.map((m) => m['id'] as String).toSet();
  if (ids.length != options.length) {
    throw const FormatException('Duplicate online modifier.');
  }
  for (final modifier in options) {
    if (!jsonRows(product['modifier_groups']).any(
      (group) =>
          (modifier['group_id'] == null ||
              modifier['group_id'] == group['id']) &&
          jsonRows(group['options']).any(
            (o) =>
                o['id'] == modifier['id'] &&
                (modifier['prefix'] ?? '') == (o['prefix'] ?? ''),
          ),
    )) {
      throw const FormatException(
        'An online modifier has changed. Refresh the catalog and review this item.',
      );
    }
  }
  final line = CartLine.fromCatalog(product, {
    'portion_id': portionId,
    'quantity': quantity,
    'note': item['note'],
  }, ids);
  // Keep source line identity: two rows of the same product are separate reviews.
  return line.withQuantity(
    quantity,
    order: {
      'online_order': {
        'id': order.id,
        'number': order.number,
        'table_id': order.tableId,
        'product_ids': order.products.map((p) => p['id']).toList(),
        if (order.status == 'accepted' && item['status'] == 'rejected')
          'previous_decisions': [
            for (final product in order.products)
              {'id': product['id'], 'status': product['status']},
          ],
      },
      'online_order_product_id': item['id'],
    },
  );
}
