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
}
