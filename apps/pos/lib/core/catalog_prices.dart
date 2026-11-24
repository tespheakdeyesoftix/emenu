import 'pos_api.dart';

bool hasCatalogPriceList(Json catalog, String id) =>
    jsonRows(catalog['price_lists']).any((rule) => rule['id'] == id);

Json catalogProductAtPriceList(Json catalog, Json product, String id) {
  final normalId = catalog['normal_price_list_id'];
  Json price(Json entry) {
    final prices = jsonObject(entry['prices_by_list'] ?? {});
    final amount = prices[id];
    return {
      ...entry,
      'price_minor': amount ?? entry['normal_price_minor'] ?? entry['price_minor'],
      'price_list_id': amount == null ? normalId : id,
    };
  }

  final priced = price(product);
  final portions = jsonRows(product['portions']).map(price).toList();
  if (portions.isEmpty) return priced;
  return {
    ...priced,
    'price_minor': portions
        .map((portion) => portion['price_minor'] as int)
        .reduce((a, b) => a < b ? a : b),
    'portions': portions,
  };
}
