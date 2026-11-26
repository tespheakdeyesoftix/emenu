import '../../core/pos_api.dart';

enum ReceiptPrintEvent { requestBill, closeSale }

class ReceiptTemplate {
  ReceiptTemplate(this.data);
  final Json data;
  String get id => data['id'] as String;
  String get name => data['name'] as String? ?? id;
  bool get isDefault => data['is_default'] == true;
  Json get layout => jsonObject(data['layout']);

  int copies(ReceiptPrintEvent event) {
    final key = event == ReceiptPrintEvent.requestBill
        ? 'request_bill_copies'
        : 'close_sale_copies';
    final count = data.containsKey(key)
        ? data[key]
        : data.containsKey('print_copies')
        ? data['print_copies']
        : 1;
    if (count is! int || count < 1 || count > 10) {
      throw const FormatException('receipt_invalid_copies');
    }
    return count;
  }

  static List<ReceiptTemplate> active(Json config) => [
    for (final row in jsonRows(
      (config['receipt_designs'] as Map?)?['templates'],
    ))
      if (row['type'] == 'pos_receipt' && row['enabled'] == true)
        ReceiptTemplate(row),
  ];
}

typedef ChooseReceiptTemplate = Future<ReceiptTemplate?> Function(
  List<ReceiptTemplate>,
);

Future<ReceiptTemplate?> selectReceiptTemplate(
  Json config,
  ChooseReceiptTemplate choose, {
  bool automatic = true,
}) async {
  final templates = ReceiptTemplate.active(config);
  if (templates.length > 1) return choose(templates);
  if (templates.isEmpty) return null;
  final only = templates.single;
  return !automatic || only.isDefault ? only : null;
}
