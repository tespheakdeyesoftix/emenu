import 'dart:convert';

import 'pos_api.dart';
import 'pricing.dart' show normalizedQuantity;

String ticketModifierText(Object? modifiers, String language) {
  if (modifiers is! List) return '';
  String label(Map row) {
    for (final key in [
      'label_$language',
      'name_$language',
      'label',
      'name',
      'label_km',
      'label_en',
      'label_zh',
    ]) {
      final value = row[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }

  final lines = <String>[];
  for (final option in modifiers) {
    if (option is! Map) {
      if (option is String && option.trim().isNotEmpty)
        lines.add(option.trim());
      continue;
    }
    final name = label(option);
    if (name.isEmpty) continue;
    var prefix = option['prefix']?.toString().trim() ?? '';
    if (prefix.isEmpty || prefix == '+') {
      prefix = option['section'] is Map ? label(option['section'] as Map) : '';
    }
    lines.add(prefix.isEmpty ? name : '$prefix $name');
  }
  return lines.join('\n');
}

Object? saleItemDisplayName(Json row, String? language) {
  final translated = row['name_$language'];
  if (translated is String && translated.trim().isNotEmpty) return translated;
  return row['product_name'] ?? row['product_code'] ?? row['product_id'];
}

List<Json> groupSaleItems(
  Iterable<Json> rows, {
  String? language,
  bool matchProductId = false,
}) {
  final groups = <String, List<Json>>{};
  for (final row in rows) {
    final modifiers = row['modifiers'] as List? ?? const [];
    final ids =
        (row['modifier_ids'] as List? ??
                modifiers.whereType<Map>().map((m) => m['id']))
            .whereType<String>()
            .toList()
          ..sort();
    final names = [
      for (final modifier in modifiers)
        ticketModifierText([modifier], language == 'en' ? 'en' : 'km'),
    ]..sort();
    final rate = row['discount_bps'] as int? ?? 0;
    final key = jsonEncode([
      if (matchProductId) row['product_id'] ?? row['product_code'],
      saleItemDisplayName(row, language),
      row['unit']?.toString().trim(),
      row['portion_id'],
      row['portion_name'],
      row['unit_price_minor'],
      rate,
      if (rate == 0) row['discount_minor'] ?? 0,
      row['is_free'] == true,
      ids,
      names,
      row['status'] == 'void',
    ]);
    (groups[key] ??= []).add(row);
  }

  final result = <Json>[];
  for (final lines in groups.values) {
    final combined = {...lines.first, 'line_number': result.length + 1};
    if (lines.length > 1) {
      final units = lines
          .map((line) => ((line['quantity'] as num) * 1000).round())
          .toList();
      final totalUnits = units.reduce((a, b) => a + b);
      combined['quantity'] = normalizedQuantity(totalUnits / 1000);
      for (final field in [
        'note',
        'free_reason',
        'discount_note',
        'void_reason',
      ]) {
        final notes = <String, int>{};
        for (final (index, line) in lines.indexed) {
          final note = (line[field] as String?)?.trim() ?? '';
          if (note.isNotEmpty) notes[note] = (notes[note] ?? 0) + units[index];
        }
        if (notes.isNotEmpty) {
          combined[field] = [
            for (final entry in notes.entries)
              if (entry.value == totalUnits)
                entry.key
              else
                '${normalizedQuantity(entry.value / 1000)} × ${entry.key}',
          ].join('\n');
        }
      }
      // Use the amounts already rounded on each sale line.
      for (final field in [
        'subtotal_minor',
        'discount_minor',
        'tax_minor',
        'tax_1_amount',
        'tax_2_amount',
        'tax_3_amount',
        'total_minor',
      ]) {
        final amounts = lines.map((line) => line[field]).whereType<int>();
        if (amounts.isNotEmpty)
          combined[field] = amounts.reduce((a, b) => a + b);
      }
    }
    result.add(combined);
  }
  return result;
}
