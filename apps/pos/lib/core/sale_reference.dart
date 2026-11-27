String saleHistoryReference(String id, [Object? documentNumber]) {
  if (documentNumber is String && documentNumber.trim().isNotEmpty)
    return documentNumber;
  final value = id.startsWith('possale_') ? id.substring(8) : id;
  if (RegExp(
    r'^[\da-f]{8}-(?:[\da-f]{4}-){3}[\da-f]{12}$',
    caseSensitive: false,
  ).hasMatch(value)) {
    return value.substring(value.length - 8).toUpperCase();
  }
  return (value.length > 8 ? value.substring(0, 8) : value).toUpperCase();
}

String displaySaleReference(String id, Object? number) =>
    number is String && number.trim().isNotEmpty
    ? number
    : '#${saleHistoryReference(id)}';
