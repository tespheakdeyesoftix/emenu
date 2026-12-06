import '../../../core/pos_api.dart';
import '../../../core/sale_reference.dart';
import '../../../core/pricing.dart' show normalizedQuantity;
import '../../../helpers/helper.dart' show catalogLabel;
import '../../sales/sale/cart_line.dart';
import '../receipt_data.dart';

enum KitchenField {
  date,
  submitter,
  profile,
  code,
  portion,
  modifiers,
  note,
  free,
  printer,
  station,
}

class KitchenOrderTemplate {
  static const defaultDateFormat = 'DD/MM/YYYY HH:mm';
  static const dateFormats = {
    defaultDateFormat: '27/11/2026 18:09',
    'DD/MM/YYYY h:mm A': '27/11/2026 6:09 PM',
    'MM/DD/YYYY h:mm A': '11/27/2026 6:09 PM',
    'YYYY-MM-DD HH:mm': '2026-11-27 18:09',
    'DD MMM YYYY HH:mm': '27 Nov 2026 18:09',
    'DD MMM YYYY h:mm A': '27 Nov 2026 6:09 PM',
  };

  KitchenOrderTemplate({
    this.title = 'Kitchen Order',
    this.showTitle = true,
    this.language = 'km',
    this.dateFormat = defaultDateFormat,
    this.rowSize = 12,
    this.actualPrinter = false,
    String voidLabel = 'VOID',
    this.strikeDeletedItems = false,
    Set<KitchenField>? fields,
  }) : voidLabel = voidLabel.trim().isEmpty ? 'VOID' : voidLabel.trim(),
       fields = Set.unmodifiable(fields ?? KitchenField.values.toSet());

  final String title, language;
  final String dateFormat;
  final int rowSize;
  final bool showTitle, actualPrinter;
  final String voidLabel;
  final bool strikeDeletedItems;
  final Set<KitchenField> fields;

  factory KitchenOrderTemplate.fromJson(Json json) => KitchenOrderTemplate(
    title: json['title'] as String? ?? 'Kitchen Order',
    showTitle: json['show_title'] != false,
    language: json['language'] == 'en' ? 'en' : 'km',
    dateFormat: dateFormats.containsKey(json['date_format'])
        ? json['date_format'] as String
        : defaultDateFormat,
    rowSize: (json['row_size'] as int? ?? 12).clamp(8, 24),
    actualPrinter: json['actual_printer'] == true,
    voidLabel: json['void_label'] as String? ?? 'VOID',
    strikeDeletedItems: json['strike_deleted_items'] == true,
    fields: json['fields'] is List
        ? KitchenField.values
              .where((f) => (json['fields'] as List).contains(f.name))
              .toSet()
        : null,
  );

  Json toJson() => {
    'title': title,
    'show_title': showTitle,
    'language': language,
    'date_format': dateFormat,
    'row_size': rowSize,
    'actual_printer': actualPrinter,
    'void_label': voidLabel,
    'strike_deleted_items': strikeDeletedItems,
    'fields': fields.map((f) => f.name).toList(),
  };

  Json item(CartLine line) {
    final portion = line.portion != null && fields.contains(KitchenField.portion)
        ? ticketPortionName(catalogLabel(line.portion!, language: language))
        : '';
    final details = [
      [
        if (line.voided) voidLabel,
        if (fields.contains(KitchenField.code)) line.product['code'],
        line.name(language),
        if (portion.isNotEmpty) '- $portion',
        if (line.isFree && fields.contains(KitchenField.free)) '– FREE',
      ].whereType<String>().where((s) => s.isNotEmpty).join(' '),
      if (fields.contains(KitchenField.modifiers))
        ticketModifierText(line.ticketModifiers, language),
      if (fields.contains(KitchenField.note) && line.note != null) line.note!,
      if (line.voided && line.order['void_reason'] != null)
        line.order['void_reason'] as String,
    ];
    return {
      'description': details.where((s) => s.isNotEmpty).join('\n'),
      'quantity': line.quantity,
      'voided': line.voided,
    };
  }

  Json get layout => {
    'version': 1,
    'date_format': dateFormat,
    'size_pt': 10,
    'blocks': [
      {
        'text': language == 'km'
            ? '***បោះពុម្ភម្តងទៀត***'
            : '***RE PRINT***',
        'align': 'center',
        'bold': true,
        'size_pt': 16,
        'when_present': 'kot.reprint',
      },
      if (showTitle)
        {'text': '{{kot.title}}', 'align': 'center', 'bold': true, 'size_pt': 16},
      {'text': '{{kot.sale_reference}}', 'align': 'center'},
      if (fields.contains(KitchenField.printer))
        {'text': '{{kot.printer}}', 'align': 'center'},
      if (fields.contains(KitchenField.profile)) {'text': '{{kot.profile}}'},
      {'text': '{{kot.table}}', 'when_present': 'kot.table'},
      {'divider': true},
      {
        'columns': [
          [
            {'text': 'Description', 'bold': true},
          ],
          [
            {'text': 'Qty', 'bold': true, 'align': 'right'},
          ],
        ],
        'widths': [4, 1],
      },
      {
        'each': 'products',
        'size_pt': rowSize,
        'blocks': [
          {
            'columns': [
              [
                {
                  'text': '{{product.description}}',
                  if (strikeDeletedItems) 'strike_when': 'product.voided',
                },
              ],
              [
                {
                  'text': '{{product.quantity}}',
                  if (strikeDeletedItems) 'strike_when': 'product.voided',
                  'bold': true,
                  'align': 'right',
                },
              ],
            ],
            'widths': [4, 1],
          },
          {'divider': true},
        ],
      },
      {
        'text': '{{kot.sequence}}',
        'align': 'center',
        'when_present': 'kot.sequence',
      },
      if (fields.contains(KitchenField.date) ||
          fields.contains(KitchenField.submitter))
        {
          'text': [
            if (fields.contains(KitchenField.date)) '{{bill.date}}',
            if (fields.contains(KitchenField.submitter)) '{{kot.submitter}}',
          ].join(' · '),
        },
      if (fields.contains(KitchenField.station))
        {'text': '{{kot.station_name}}', 'when_present': 'kot.station_name'},
    ],
  };

  ReceiptData sample({
    String? printerName,
    String? stationName,
    required DateTime submittedAt,
    required String profile,
    required String cashier,
    required String timezone,
  }) {
    const lines = [
      CartLine(
        {'code': 'C01', 'name': 'Iced coffee', 'name_km': 'កាហ្វេទឹកកក'},
        quantity: 2,
        portion: {'label': 'Large', 'label_km': 'ធំ'},
        modifiers: [
          {'label': 'Oat milk', 'label_km': 'ទឹកដោះអូត', 'prefix': 'Add'},
        ],
        note: 'Less ice',
      ),
      CartLine({'code': 'T02', 'name': 'Tea', 'name_km': 'តែ'}, isFree: true),
    ];
    return ticket(
      {
        'bill_id': 'possale_12345678-1234-4567-89ab-123456abcdef',
        'station_name': stationName,
        'date': submittedAt.toUtc().toIso8601String(),
        'profile': profile,
        'submitter': cashier,
        'timezone': timezone,
        'table': 'A01',
      },
      KitchenPage([
        ...lines.map(item),
        item(const CartLine(
          {'code': 'T03', 'name': 'Lemon tea', 'name_km': 'តែក្រូចឆ្មា'},
          order: {'status': 'void'},
        )),
      ]),
      printerName ?? (actualPrinter ? 'Grill station' : 'Kitchen Printer'),
    );
  }

  ReceiptData ticket(Json batch, KitchenPage page, String printerName) =>
      ReceiptData({
        'sale': {'id': batch['bill_id'], 'status': 'kitchen_order'},
        'business': {'timezone': batch['timezone']},
        'bill': {'date': batch['date']},
        'kot': {
          ...batch,
          'title': title,
          'sale_reference': displaySaleReference(batch['bill_id'] as String, null),
          'printer': printerName,
          'sequence': page.sequence,
        },
        'products': page.items,
      });
}

class KitchenPage {
  const KitchenPage(this.items, [this.sequence]);
  final List<Json> items;
  final String? sequence;
}

// Fractional portions keep their remainder on the last ticket.
Iterable<KitchenPage> kitchenPages(
  String grouping,
  List<Json> items, {
  String sequenceSeparator = ' / ',
}) sync* {
  if (items.isEmpty) return;
  if (grouping == 'Order') {
    yield KitchenPage(items);
    return;
  }
  for (final item in items) {
    if (grouping == 'Line Item') {
      yield KitchenPage([item]);
    } else if (grouping == 'Quantity') {
      final qty = item['quantity'] as num;
      final count = qty.ceil();
      for (var i = 0; i < count; i++) {
        yield KitchenPage([
          {...item, 'quantity': normalizedQuantity((qty - i).clamp(0, 1))},
        ], '${i + 1}$sequenceSeparator$count');
      }
    } else {
      throw FormatException('Unknown kitchen printer grouping: $grouping');
    }
  }
}
