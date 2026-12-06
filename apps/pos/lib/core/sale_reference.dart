final _uuidReferencePattern = RegExp(
  r'^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$',
  caseSensitive: false,
);

String saleHistoryReference(String id, [Object? documentNumber]) {
  if (documentNumber is String && documentNumber.trim().isNotEmpty) {
    return documentNumber;
  }
  final value = id.startsWith('possale_') ? id.substring(8) : id;
  if (_uuidReferencePattern.hasMatch(value)) {
    return value.substring(value.length - 8).toUpperCase();
  }
  return (value.length > 8 ? value.substring(0, 8) : value).toUpperCase();
}

String displaySaleReference(String id, Object? number) =>
    number is String && number.trim().isNotEmpty
    ? number
    : '#${saleHistoryReference(id)}';

String displayRequestBillReference(String id, Object? number) {
  final reference = number is String && number.trim().isNotEmpty
      ? number.trim()
      : id.startsWith('possale_')
      ? id.substring(8)
      : id;
  if (_uuidReferencePattern.hasMatch(reference)) {
    return '#${reference.split('-').last.toUpperCase()}';
  }
  return displaySaleReference(id, number);
}
