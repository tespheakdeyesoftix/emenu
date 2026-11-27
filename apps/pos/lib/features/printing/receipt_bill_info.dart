import '../../core/pos_api.dart';

enum BillValueFormat {
  standard,
  dateTime,
  date,
  isoDate,
  time24,
  time12,
  amountOnly,
  currencyCode,
  grouped;

  String? get datePattern => switch (this) {
    dateTime => 'DD/MM/YYYY HH:mm',
    date => 'DD/MM/YYYY',
    isoDate => 'YYYY-MM-DD',
    time24 => 'HH:mm',
    time12 => 'h:mm A',
    _ => null,
  };
}

enum BillInfoField {
  number('bill.number'),
  date('bill.date'),
  table('bill.table'),
  cashier('bill.cashier'),
  customer('sale.customer_name'),
  guests('sale.guest_cover'),
  note('sale.note'),
  currency('sale.currency'),
  subtotal('sale.subtotal'),
  discount('sale.discount'),
  tax('sale.tax'),
  tip('sale.tip'),
  total('sale.payable');

  const BillInfoField(this.path);
  final String path;
  List<BillValueFormat> get formats => switch (this) {
    date => const [
      BillValueFormat.standard,
      BillValueFormat.dateTime,
      BillValueFormat.date,
      BillValueFormat.isoDate,
      BillValueFormat.time24,
      BillValueFormat.time12,
    ],
    subtotal || discount || tax || tip || total => const [
      BillValueFormat.standard,
      BillValueFormat.amountOnly,
      BillValueFormat.currencyCode,
    ],
    guests => const [BillValueFormat.standard, BillValueFormat.grouped],
    _ => const [BillValueFormat.standard],
  };
}

enum BillInfoAlign { left, center, right }

class BillInfoCell {
  const BillInfoCell(
    this.field, {
    this.label = '',
    this.labelAlign = BillInfoAlign.left,
    this.valueAlign = BillInfoAlign.left,
    this.stacked = false,
    this.format = BillValueFormat.standard,
  });

  final BillInfoField field;
  final String label;
  final BillInfoAlign labelAlign, valueAlign;
  final bool stacked;
  final BillValueFormat format;
  static const maxLabelLength = 60;

  static BillInfoCell? read(Object? data) {
    if (data is! Map) return null;
    final field = BillInfoField.values
        .where((f) => f.name == data['field'])
        .firstOrNull;
    if (field == null) return null;
    BillInfoAlign align(String key) =>
        BillInfoAlign.values.where((v) => v.name == data[key]).firstOrNull ??
        BillInfoAlign.left;
    return BillInfoCell(
      field,
      label: data['label'] is String ? data['label'] : '',
      labelAlign: align('label_align'),
      valueAlign: align('value_align'),
      stacked: data['stacked'] == true,
      format:
          field.formats.where((f) => f.name == data['format']).firstOrNull ??
          BillValueFormat.standard,
    );
  }

  Json toJson() => {
    'field': field.name,
    'label': label.trim(),
    'label_align': labelAlign.name,
    'value_align': valueAlign.name,
    'stacked': stacked,
    'format': format.name,
  };
}

class ReceiptBillInfo {
  const ReceiptBillInfo([
    this.cells = const [
      [BillInfoCell(BillInfoField.number)],
      [BillInfoCell(BillInfoField.date)],
      [BillInfoCell(BillInfoField.table, label: 'Table')],
      [BillInfoCell(BillInfoField.cashier, label: 'Cashier')],
    ],
  ]);
  final List<List<BillInfoCell?>> cells;
  static const maxRows = 8, maxColumns = 3;

  factory ReceiptBillInfo.fromJson(Object? saved) {
    final rows = saved is Map ? saved['cells'] : null;
    if (rows is! List || rows.isEmpty || rows.length > maxRows) {
      return const ReceiptBillInfo();
    }
    final first = rows.first;
    if (first is! List || first.isEmpty || first.length > maxColumns) {
      return const ReceiptBillInfo();
    }
    final cells = <List<BillInfoCell?>>[];
    for (final row in rows) {
      if (row is! List || row.length != first.length) {
        return const ReceiptBillInfo();
      }
      cells.add(row.map(BillInfoCell.read).toList());
    }
    return ReceiptBillInfo(cells);
  }

  Json toJson() => {
    'cells': [
      for (final row in cells) [for (final cell in row) cell?.toJson()],
    ],
  };

  List<Json> get blocks => [
    for (final row in cells)
      {
        'columns': [
          for (final cell in row)
            [
              if (cell != null) {'bill_cell': cell.toJson()},
            ],
        ],
      },
  ];
}
