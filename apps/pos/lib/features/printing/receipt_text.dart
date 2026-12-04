import 'dart:math' as math;

import 'package:flutter/material.dart' show StringCharacters;

import '../../core/pos_api.dart';
import 'receipt_bill_info.dart';
import 'receipt_data.dart';
import 'receipt_fields.dart';

String receiptText(ReceiptData data, Json layout) {
  final receipt = _ReceiptText(
    ReceiptFields(data, {...layout, 'date_format': 'DD/MM/YYYY HH:mm'}),
  );
  final width = layout['paper_mm'] == 58 ? 34 : 40;
  return receipt
      .blocks(jsonRows(layout['blocks']), const {}, width)
      .map((line) => line.trimRight())
      .join('\n');
}

class _ReceiptText {
  _ReceiptText(this.fields);

  final ReceiptFields fields;

  List<String> blocks(
    List<Json> blocks,
    Json scope,
    int width, [
    String align = 'left',
  ]) => [
    for (final block in blocks)
      if (fields.visible(block, scope))
        ..._block(block, scope, width, block['align'] as String? ?? align),
  ];

  List<String> _block(Json block, Json scope, int width, String align) {
    if (block['text'] case final String text) {
      return _lines(fields.interpolate(text, scope), width, align);
    }
    if (block['divider'] == true) return ['-' * width];
    if (block.containsKey('receipt_number_code')) return [];
    if (block.containsKey('logo_mm')) {
      return blocks(jsonRows(block['beside']), scope, width, align);
    }
    if (block.containsKey('bill_cell')) {
      final cell = BillInfoCell.read(block['bill_cell']);
      if (cell == null) return [];
      final value = cell.format == BillValueFormat.isoDate
          ? fields.date(
              fields.raw(cell.field.path, scope).toString(),
              'DD/MM/YYYY',
            )
          : fields.billCellValue(cell, scope);
      if (value.trim().isEmpty) return [];
      final label = cell.label.trim();
      final labelAlign = cell.labelAlign.name;
      final valueAlign = cell.valueAlign.name;
      if (label.isEmpty) return _lines(value, width, valueAlign);
      if (cell.stacked) {
        return [
          ..._lines(label, width, labelAlign),
          ..._lines(value, width, valueAlign),
        ];
      }
      return labelAlign == valueAlign
          ? _lines('$label $value', width, valueAlign)
          : _pair(label, value, width, labelAlign, valueAlign);
    }
    if (block['summary_amount'] case final String field) {
      return _pair(
        fields.interpolate(block['label'] as String, scope),
        fields.format(field, scope),
        width,
        'left',
        'right',
      );
    }
    if (block['columns'] case final List columns when columns.isNotEmpty) {
      final sizes = _widths(
        (block['widths'] as List?)?.cast<num>() ??
            List<num>.filled(columns.length, 1),
        width,
      );
      return _joinCells([
        for (final (index, column) in columns.indexed)
          blocks(jsonRows(column), scope, sizes[index], align),
      ], sizes);
    }
    if (block['each'] case final String source) {
      final children = jsonRows(block['blocks']);
      return [
        for (final rowScope in fields.repeatedScopes(source, scope))
          ...blocks(children, rowScope, width, align),
      ];
    }
    return _table(block, scope, width);
  }

  List<String> _table(Json block, Json scope, int width) {
    final payments = block.containsKey('payments');
    final source = payments ? 'payments' : 'products';
    final columns = jsonRows(block[payments ? 'payments' : 'items']);
    if (columns.isEmpty) return [];
    final sizes = _widths(
      columns.map((column) => column['width'] as num).toList(),
      width,
    );
    final rows = !payments && block['group_products'] == true
        ? fields.groupedProducts()
        : jsonRows(fields.data.value[source]);
    final parts = jsonRows(block['description']);
    final descriptionIndex = columns.indexWhere(
      (column) => column['field'] == 'description',
    );
    final headers = [for (final col in columns) col['label'] as String? ?? ''];
    List<String> row(List<String> values) => _joinCells([
      for (final (index, column) in columns.indexed)
        _lines(
          values[index],
          sizes[index],
          column['align'] as String? ??
              (column['field'] == 'description' ? 'left' : 'right'),
        ),
    ], sizes);
    String cell(Json column, Json rowScope) {
      final field = column['field'] as String;
      if (field != 'description') return fields.format(field, rowScope);
      return fields
          .descriptionParts(parts, rowScope)
          .map((part) => '${part.separator}${part.text}')
          .join();
    }

    final values = [
      for (final item in rows)
        [
          for (final column in columns)
            cell(column, {...scope, payments ? 'payment' : 'product': item}),
        ],
    ];
    for (final (index, header) in headers.indexed) {
      if (index == descriptionIndex) continue;
      final longest = values.fold(header.characters.length, (length, row) {
        return math.max(length, row[index].characters.length);
      });
      final needed = longest.clamp(1, 9);
      if (descriptionIndex >= 0 && sizes[index] < needed) {
        final extra = math.min(
          needed - sizes[index],
          sizes[descriptionIndex] - 6,
        );
        if (extra > 0) {
          sizes[index] += extra;
          sizes[descriptionIndex] -= extra;
        }
      }
    }
    final indent = descriptionIndex < 0
        ? 0
        : sizes.take(descriptionIndex).fold(0, (sum, size) => sum + size + 1);
    List<String> itemRows(List<String> item) {
      if (descriptionIndex < 0) return row(item);
      final description = item[descriptionIndex].split('\n');
      return [
        ...row([...item]..[descriptionIndex] = description.first),
        for (final detail in _lines(
          description.skip(1).join('\n'),
          width - indent,
          'left',
        ))
          ' ' * indent + detail,
      ];
    }

    return [
      ...row(headers),
      if ((block['header'] as Map?)?['underline'] == true) '-' * width,
      for (final (index, item) in values.indexed) ...[
        if (index > 0 && block['item_divider'] == true) '-' * width,
        ...itemRows(item),
      ],
    ];
  }
}

List<int> _widths(List<num> weights, int width) {
  var remaining = width - weights.length + 1;
  var weight = weights.reduce((a, b) => a + b);
  final sizes = <int>[];
  for (final (index, value) in weights.indexed) {
    final slots = weights.length - index;
    final size = slots == 1
        ? remaining
        : (remaining * value / weight).round().clamp(1, remaining - slots + 1);
    sizes.add(size);
    remaining -= size;
    weight -= value;
  }
  return sizes;
}

List<String> _pair(
  String label,
  String value,
  int width,
  String labelAlign,
  String valueAlign,
) {
  if (value.isEmpty || width < 6) {
    return _lines('$label $value', width, labelAlign);
  }
  final valueWidth = value.characters.length.clamp(1, width * 2 ~/ 3);
  final sizes = [width - valueWidth - 1, valueWidth];
  return _joinCells([
    _lines(label, sizes.first, labelAlign),
    _lines(value, sizes.last, valueAlign),
  ], sizes);
}

List<String> _joinCells(List<List<String>> cells, List<int> widths) {
  final height = cells.map((cell) => cell.length).reduce(math.max);
  return [
    for (var row = 0; row < height; row++)
      [
        for (final (column, cell) in cells.indexed)
          if (row < cell.length)
            cell[row] + ' ' * (widths[column] - cell[row].characters.length)
          else
            ' ' * widths[column],
      ].join(' '),
  ];
}

List<String> _lines(String text, int width, String align) {
  if (text.trim().isEmpty) return [];
  final lines = <String>[];
  for (final paragraph in text.replaceAll('\t', ' ').split('\n')) {
    var remaining = paragraph.trim().characters;
    while (remaining.length > width) {
      final prefix = remaining.take(width).toString();
      final space = prefix.lastIndexOf(' ');
      final count = space > 0 && remaining.elementAt(width) != ' '
          ? prefix.substring(0, space).characters.length
          : width;
      lines.add(remaining.take(count).toString().trimRight());
      remaining = remaining.skip(count).toString().trimLeft().characters;
    }
    lines.add(remaining.toString());
  }
  return [
    for (final line in lines)
      switch (align) {
        'right' => ' ' * (width - line.characters.length) + line,
        'center' => ' ' * ((width - line.characters.length) ~/ 2) + line,
        _ => line,
      },
  ];
}
