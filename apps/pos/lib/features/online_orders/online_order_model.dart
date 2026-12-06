import 'package:timezone/timezone.dart' as tz;

import '../../core/pos_api.dart';

DateTime onlineOrderLocalTime(DateTime time, String? timezone) {
  if (timezone != null) {
    try {
      return tz.TZDateTime.from(time, tz.getLocation(timezone));
    } on tz.LocationNotFoundException {
      return time.toLocal();
    }
  }
  return time.toLocal();
}

class OnlineOrder {
  const OnlineOrder(this.data, [this.products = const []]);
  final Json data;
  final List<Json> products;
  String get id => data['id'] as String;
  String get number => '${data['order_number'] ?? id}';
  String get status => '${data['status'] ?? 'submitted'}';
  String? get tableId => data['table_id'] as String?;
  String get table => '${data['table_code'] ?? data['table_label'] ?? '—'}';
  String get date => '${data['posting_date'] ?? ''}';
  String get currency => '${data['currency'] ?? 'USD'}';
  num get total => (data['total_amount'] as num?) ?? 0;
  num get quantity => (data['total_quantity'] as num?) ?? 0;
  DateTime? get submittedAt => DateTime.tryParse('${data['submitted_at']}');
  bool get submitted => status == 'submitted';
  bool get canReaccept =>
      status == 'accepted' &&
      products.any((item) => item['status'] == 'rejected');
  bool canSelect(Json item) =>
      submitted || (status == 'accepted' && item['status'] == 'rejected');
  factory OnlineOrder.detail(Json response) => OnlineOrder(
    jsonObject(response['order']),
    jsonRows(response['products']),
  );
}
