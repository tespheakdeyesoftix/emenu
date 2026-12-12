import 'dart:convert';

import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import 'cart_line.dart';

const maxSplitBills = 50;

typedef SplitBillPart = ({
  List<CartLine> lines,
  BillDiscount? discount,
  BillTotals totals,
  int billDiscount,
  int? guests,
});

Json splitBillQuote(Json quote, int rounding) {
  final profile = jsonObject(quote['profile']);
  return {
    ...quote,
    'profile': {
      ...profile,
      'config': {
        ...jsonObject(profile['config']),
        'split_rounding_minor': rounding,
      },
    },
  };
}

int splitQuantityUnits(num quantity) => (quantity * 1000).round();

List<int> _divide(int amount, List<int> weights) {
  final denominator = weights.fold<int>(0, (sum, value) => sum + value);
  if (denominator == 0) return [amount, ...List.filled(weights.length - 1, 0)];
  final divisor = BigInt.from(denominator);
  final factor = BigInt.from(amount) * BigInt.two;
  var accumulated = 0;
  var previous = 0;
  return [
    for (final weight in weights)
      (() {
        accumulated += weight;
        final next = ((factor * BigInt.from(accumulated) + divisor) ~/
                (divisor * BigInt.two))
            .toInt();
        final share = next - previous;
        previous = next;
        return share;
      })(),
  ];
}

List<SplitBillPart> priceSplitBill(
  List<CartLine> original,
  List<List<int>> quantities,
  Json config,
  BillDiscount? discount,
  int total,
  int? guests, {
  bool allowSingle = false,
  int preferredTimingPart = 0,
}) {
  if (original.isEmpty ||
      quantities.length < (allowSingle ? 1 : 2) ||
      quantities.length > maxSplitBills ||
      quantities.any((part) =>
          part.length != original.length ||
          part.any((units) => units < 0 || units > 999000) ||
          part.every((units) => units == 0))) {
    throw const FormatException('INVALID_SPLIT');
  }
  final baseConfig = {...config, 'split_rounding_minor': 0};
  final parts = List.generate(quantities.length, (_) => <CartLine>[]);
  for (final (index, line) in original.indexed) {
    final portions = quantities.map((part) => part[index]).toList();
    if (portions.fold<int>(0, (sum, units) => sum + units) !=
        splitQuantityUnits(line.quantity)) {
      throw const FormatException('INVALID_SPLIT');
    }
    final weights = [
      for (final units in portions)
        units == 0
            ? 0
            : line.withQuantity(units / 1000, discount: 0)
                  .totals(baseConfig)
                  .subtotal,
    ];
    final capacity = weights.fold<int>(0, (sum, value) => sum + value);
    final shares = _divide(line.discount.clamp(0, capacity), weights);
    final timingPart = preferredTimingPart >= 0 && portions[preferredTimingPart] > 0
        ? preferredTimingPart
        : portions.indexWhere((units) => units > 0);
    final orderWithoutTiming = {...line.order}..remove('service_timings');
    for (final (part, units) in portions.indexed) {
      if (units == 0) continue;
      parts[part].add(line.withQuantity(
        normalizedQuantity(units / 1000),
        discount: shares[part],
        order: part == timingPart ? line.order : orderWithoutTiming,
      ));
    }
  }
  final weights = [
    for (final part in parts)
      part.where((line) => line.eligibleForBillDiscount)
          .fold<int>(0, (sum, line) => sum + line.totals(baseConfig).subtotal),
  ];
  final capacity = weights.fold<int>(0, (sum, value) => sum + value);
  final originalDiscount = CartLine.billTotals(original, config, discount);
  final fixed = _divide(originalDiscount.billDiscount.clamp(0, capacity), weights);
  final discounts = [
    for (var i = 0; i < parts.length; i++)
      discount?.amount == null
          ? discount
          : fixed[i] == 0
          ? null
          : (amount: fixed[i], bps: null, note: discount!.note),
  ];
  final quotes = [
    for (final (index, part) in parts.indexed)
      CartLine.billTotals(part, baseConfig, discounts[index]),
  ];
  final totals = quotes.map((quote) => quote.totals.total).toList();
  final standardTotal = totals.fold<int>(0, (sum, value) => sum + value);
  // Allocate any minor-unit drift without charging more than the original.
  final targets = standardTotal == total ? totals : _divide(total, totals);
  return [
    for (final (index, part) in parts.indexed)
      (() {
        final quote = CartLine.billTotals(part, {
          ...baseConfig,
          'split_rounding_minor': targets[index] - totals[index],
        }, discounts[index]);
        final count = guests == null
            ? 0
            : guests ~/ parts.length + (index < guests % parts.length ? 1 : 0);
        return (
          lines: part,
          discount: discounts[index],
          totals: quote.totals,
          billDiscount: quote.billDiscount,
          guests: count == 0 ? null : count,
        );
      })(),
  ];
}

typedef TableSplitSource = ({
  List<CartLine> lines,
  Json config,
  BillDiscount? discount,
  int total,
  int? guests,
});

Json _tableSplitConfig(Json bill) =>
    jsonObject(jsonObject(jsonObject(bill['quote_context'])['profile'])['config']);

TableSplitSource tableSplitSource(Json bill) => (
  lines: CartLine.billLines(bill),
  config: _tableSplitConfig(bill),
  discount: readBillDiscount(bill['bill_discount']),
  total: bill['total_minor'] as int,
  guests: bill['guest_cover'] as int?,
);

bool compatibleTableSplitBills(Json first, Json other) {
  if (first['currency'] != other['currency'] ||
      first['quote_context'] is! Map ||
      other['quote_context'] is! Map) {
    return false;
  }
  String tax(Json config) {
    final rule = defaultTaxRule(config);
    final legacy = legacyTaxSettings(config);
    return rule == null
        ? jsonEncode([legacy['tax_mode'] ?? 'disabled', legacy['tax_rate_bps'] ?? 0])
        : jsonEncode(rule);
  }
  return tax(_tableSplitConfig(first)) == tax(_tableSplitConfig(other));
}

bool tableSplitUnchanged(int destination, List<int> units, List<TableSplitSource> sources) {
  var offset = 0;
  for (final (index, source) in sources.indexed) {
    for (final line in source.lines) {
      if (units[offset++] != (destination == index ? splitQuantityUnits(line.quantity) : 0)) {
        return false;
      }
    }
  }
  return true;
}

List<SplitBillPart?> priceTableSplit(
  List<TableSplitSource> sources,
  List<List<int>> quantities,
  String lineKeySeed,
) {
  final columns = sources.fold<int>(0, (count, source) => count + source.lines.length);
  if (sources.isEmpty || quantities.length < sources.length ||
      quantities.length > maxSplitBills ||
      quantities.any((row) => row.length != columns)) {
    throw const FormatException('INVALID_SPLIT');
  }
  final allocations = List.generate(quantities.length, (_) => <SplitBillPart>[]);
  var offset = 0;
  for (final (origin, source) in sources.indexed) {
    final end = offset + source.lines.length;
    final destinations = <int>[];
    final rows = <List<int>>[];
    for (final (destination, row) in quantities.indexed) {
      final slice = row.sublist(offset, end);
      if (slice.every((units) => units == 0)) continue;
      destinations.add(destination);
      rows.add(slice);
    }
    final portions = priceSplitBill(
      source.lines, rows, source.config, source.discount, source.total, source.guests,
      allowSingle: true,
      preferredTimingPart: destinations.indexOf(origin),
    );
    for (final (index, destination) in destinations.indexed) {
      final part = portions[index];
      if (destination == origin) {
        allocations[destination].add(part);
        continue;
      }
      var line = 0;
      final moved = <CartLine>[
        for (final (column, units) in rows[index].indexed)
          if (units > 0)
            _withMovedLineKey(part.lines[line++], '${lineKeySeed}_${offset + column}'),
      ];
      allocations[destination].add((
        lines: moved, discount: part.discount, totals: part.totals,
        billDiscount: part.billDiscount, guests: part.guests,
      ));
    }
    offset = end;
  }
  return [
    for (final (index, portions) in allocations.indexed)
      if (portions.isEmpty) null
      else if (portions.length == 1) portions.single
      else _combineTableParts(portions, sources[index < sources.length ? index : 0].config),
  ];
}

CartLine _withMovedLineKey(CartLine line, String key) => line.withQuantity(
  line.quantity,
  order: {...line.order, 'line_key': key},
);

SplitBillPart _combineTableParts(List<SplitBillPart> portions, Json config) {
  final lines = portions.expand((part) => part.lines).toList();
  final baseConfig = {...config, 'split_rounding_minor': 0};
  final originalTotal = portions.fold<int>(0, (sum, part) => sum + part.totals.total);
  final amount = portions.fold<int>(0, (sum, part) => sum + part.billDiscount);
  final guestCount = portions.fold<int>(0, (sum, part) => sum + (part.guests ?? 0));
  final notes = portions.map((part) => part.discount?.note).nonNulls.toSet().join(' / ');
  final commonRate = portions.first.discount;
  final useRate = commonRate?.bps != null &&
      portions.every((part) => part.discount == commonRate) &&
      CartLine.billTotals(lines, baseConfig, commonRate).billDiscount == amount;
  final BillDiscount? discount = amount == 0
      ? null
      : useRate
      ? commonRate
      : (amount: amount, bps: null, note: notes.length > 500 ? notes.substring(0, 500) : notes);
  final standard = CartLine.billTotals(lines, baseConfig, discount);
  final result = CartLine.billTotals(lines, {
    ...baseConfig,
    'split_rounding_minor': originalTotal - standard.totals.total,
  }, discount);
  return (
    lines: lines,
    discount: discount,
    totals: result.totals,
    billDiscount: result.billDiscount,
    guests: guestCount == 0 ? null : guestCount.clamp(1, 1000),
  );
}
