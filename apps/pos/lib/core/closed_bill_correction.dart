import 'pos_api.dart';
import 'register_database.dart';

bool matchesCorrectionPeriod(Json config, Json current, Json paid) {
  bool matches(String setting, String field) {
    final original = paid[field];
    return original == null
        ? config[setting] != true
        : current[field] == original;
  }

  return matches('working_day_enabled', 'working_day_id') &&
      matches('cashier_shift_enabled', 'shift_id');
}

Json paidSalePeriod(LocalSale sale) {
  final request = jsonObjectFromString(sale.request);
  return {
    ...?request['draft']?['expected_context'] as Map<String, dynamic>?,
    ...?request['receipt'] as Map<String, dynamic>?,
    if (sale.settlement != null) ...jsonObjectFromString(sale.settlement!),
  };
}
