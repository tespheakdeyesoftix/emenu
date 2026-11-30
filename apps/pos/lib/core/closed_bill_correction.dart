import 'pos_api.dart';
import 'register_database.dart';

bool matchesCorrectionPeriod(Json config, Json current, Json paid) {
  bool matches(String field) =>
      current[field] != null && current[field] == paid[field];
  return (config['working_day_enabled'] != true || matches('working_day_id')) &&
      (config['cashier_shift_enabled'] != true || matches('shift_id'));
}

Json paidSalePeriod(LocalSale sale) {
  final request = jsonObjectFromString(sale.request);
  return {
    ...?request['draft']?['expected_context'] as Map<String, dynamic>?,
    ...?request['receipt'] as Map<String, dynamic>?,
    if (sale.settlement != null) ...jsonObjectFromString(sale.settlement!),
  };
}
