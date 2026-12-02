import 'pos_api.dart';
import 'currency_format.dart';

const maxPosAmount = 100000000000;

// POS quantities are stored to the nearest thousandth of a unit.
num normalizedQuantity(num value) {
  final units = (value * 1000).round();
  return units % 1000 == 0 ? units ~/ 1000 : units / 1000;
}

bool validSaleQuantity(num value) =>
    value.isFinite &&
    value > 0 &&
    value <= 999 &&
    normalizedQuantity(value) == value;

Json legacyTaxSettings(Json config) =>
    config['legacy_tax'] is Map ? jsonObject(config['legacy_tax']) : config;

Json withCurrentTaxSettings(Json saved, Json current) => {
  ...saved,
  for (final key in [
    'tax_rules',
    'default_tax_rule_id',
    'default_tax_rule',
    'legacy_tax',
    'tax_mode',
    'tax_rate_bps',
  ])
    key: current[key],
  if (saved['sale_tax_rule'] is Map)
    'sale_tax_rule':
        jsonRows(current['tax_rules'])
            .where(
              (rule) => rule['id'] == (saved['sale_tax_rule'] as Map)['id'],
            )
            .firstOrNull ??
        saved['sale_tax_rule'],
};

Json? defaultTaxRule(Json config) {
  final saleRule = config['sale_tax_rule'];
  if (saleRule is Map) return jsonObject(saleRule);
  final selected = config['default_tax_rule'];
  if (selected is Map) return jsonObject(selected);
  final id = config['default_tax_rule_id'];
  if (id is! String || id.isEmpty) return null;
  return jsonRows(config['tax_rules'])
      .where((rule) => rule['id'] == id)
      .firstOrNull;
}

List<Json> saleTaxLines(
  Json snapshot, {
  required String taxLabel,
  required String unitemizedLabel,
  required String Function(String label, String percent) labelWithRate,
}) {
  final rule = snapshot['tax_rule'] as Map?;
  final legacyRate = (snapshot['tax_rate_bps'] as num? ?? 0) / 100;
  final total = snapshot['tax_minor'] as int?;
  final mode = rule?['tax_mode'] ?? snapshot['tax_mode'];
  final rows = <Json>[];
  for (var i = 1; i <= 3; i++) {
    final rate =
        rule?['tax_${i}_rate'] as num? ??
        (rule == null && i == 1 ? legacyRate : 0);
    final amount = snapshot['tax_${i}_amount'] as int? ?? 0;
    if (amount == 0 && (mode == 'disabled' || rate <= 0)) continue;
    final name = (rule?['tax_${i}_name'] as String?)?.trim();
    final label = name != null && name.isNotEmpty
        ? name
        : rule == null
        ? taxLabel
        : '$taxLabel $i';
    final percent = rate == rate.truncate()
        ? rate.truncate().toString()
        : rate.toString();
    rows.add({
      'label': rate > 0 ? labelWithRate(label, percent) : label,
      'amount_minor': amount,
    });
  }
  // Older snapshots may have only the charged tax, without component amounts.
  if (total != null &&
      rows.fold<int>(0, (sum, row) => sum + (row['amount_minor'] as int)) !=
          total) {
    if (total == 0) return [];
    return [
      {
        'label': rows.length == 1 ? rows.single['label'] : unitemizedLabel,
        'amount_minor': total,
      },
    ];
  }
  return rows;
}

class BillTotals {
  const BillTotals({
    required this.gross,
    required this.subtotal,
    required this.discount,
    required this.tax1,
    required this.tax2,
    required this.tax3,
    required this.total,
    this.rounding = 0,
  });

  final int gross;
  final int subtotal;
  final int discount;
  final int tax1;
  final int tax2;
  final int tax3;
  final int total;
  final int rounding;
  int get tax => tax1 + tax2 + tax3;

  Json get amounts => {
    'subtotal_minor': subtotal,
    'discount_minor': discount,
    'tax_1_amount': tax1,
    'tax_2_amount': tax2,
    'tax_3_amount': tax3,
    'tax_minor': tax,
    'total_minor': total,
    if (rounding != 0) 'split_rounding_minor': rounding,
  };
}

class DiscountExceedsSubtotal extends FormatException {
  const DiscountExceedsSubtotal()
    : super('The discount exceeds the line subtotal.');
}

typedef BillDiscount = ({int? amount, int? bps, String note});

BillDiscount? readBillDiscount(Object? value) {
  if (value == null) return null;
  if (value is Map) {
    final amount = value['amount_minor'];
    final bps = value['percent_bps'];
    final note = value['note'];
    if ((amount == null && bps is int && bps > 0 && bps <= 10000 ||
            bps == null &&
                amount is int &&
                amount > 0 &&
                amount <= maxPosAmount) &&
        note is String &&
        note.trim().isNotEmpty &&
        note.trim().length <= 500) {
      return (amount: amount as int?, bps: bps as int?, note: note.trim());
    }
  }
  throw const FormatException('INVALID_BILL_DISCOUNT');
}

Json? billDiscountJson(BillDiscount? discount) => discount == null
    ? null
    : {
        'amount_minor': ?discount.amount,
        'percent_bps': ?discount.bps,
        'note': discount.note,
      };

int billDiscountAmount(BillDiscount? discount, int subtotal) {
  if (discount == null || subtotal == 0) return 0;
  if (discount.amount case final amount?) return amount.clamp(0, subtotal);
  return _roundRatio(
    BigInt.from(subtotal) * BigInt.from(discount.bps!),
    BigInt.from(10000),
  ).toInt();
}

({BillTotals totals, int billDiscount}) calculateBillTotals(
  List<BillTotals> items,
  BillDiscount? discount,
  BillTotals Function(int index, int discount) reprice, {
  required bool Function(int index) eligibleForBillDiscount,
  int rounding = 0,
}) {
  var base = 0;
  for (final (index, item) in items.indexed) {
    if (eligibleForBillDiscount(index)) base += item.subtotal;
  }
  final applied = billDiscountAmount(discount, base);
  final divisor = BigInt.from(base);
  final discountUnits = BigInt.from(applied);
  var netThroughLine = 0;
  var allocated = 0;
  var gross = 0, subtotal = 0, itemDiscount = 0, tax1 = 0, tax2 = 0, tax3 = 0;
  for (final (index, item) in items.indexed) {
    var priced = item;
    if (applied != 0 && eligibleForBillDiscount(index)) {
      // Round cumulatively so the line shares add up to the exact discount.
      netThroughLine += item.subtotal;
      final cumulative = _roundRatio(
        discountUnits * BigInt.from(netThroughLine),
        divisor,
      ).toInt();
      if (cumulative != allocated) {
        priced = reprice(index, cumulative - allocated);
      }
      allocated = cumulative;
    }
    gross += item.gross;
    subtotal += item.subtotal;
    itemDiscount += item.discount;
    tax1 += priced.tax1;
    tax2 += priced.tax2;
    tax3 += priced.tax3;
  }
  final unrounded = subtotal - itemDiscount - applied + tax1 + tax2 + tax3;
  final adjustment = rounding < -unrounded ? -unrounded : rounding;
  return (
    totals: BillTotals(
      gross: gross,
      subtotal: subtotal,
      discount: itemDiscount + applied,
      tax1: tax1,
      tax2: tax2,
      tax3: tax3,
      total: unrounded + adjustment,
      rounding: adjustment,
    ),
    billDiscount: applied,
  );
}

BigInt _roundRatio(BigInt numerator, BigInt denominator) =>
    (BigInt.two * numerator + denominator) ~/ (BigInt.two * denominator);

int _round(BigInt numerator, BigInt denominator) {
  final rounded = _roundRatio(numerator.abs(), denominator);
  if (rounded > BigInt.from(maxPosAmount)) {
    throw const FormatException('The amount exceeds the register limit.');
  }
  return (numerator.isNegative ? -rounded : rounded).toInt();
}

(BigInt, BigInt) _taxRate(num value) {
  if (!value.isFinite || value < 0 || value > 100) {
    throw const FormatException('Invalid tax rate.');
  }
  final match = RegExp(r'^(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$')
      .firstMatch(value.toString())!;
  final fraction = match.group(2) ?? '';
  final digits = BigInt.parse(match.group(1)! + fraction);
  final scale = fraction.length - int.parse(match.group(3) ?? '0');
  return scale < 0
      ? (digits * BigInt.from(10).pow(-scale), BigInt.one)
      : (digits, BigInt.from(10).pow(scale));
}

BillTotals lineTotals({
  required int unitPrice,
  required num quantity,
  required String taxMode,
  required int taxRateBps,
  int discount = 0,
  int? discountBps,
  Json? taxRule,
}) {
  if (unitPrice < 0 ||
      !validSaleQuantity(quantity) ||
      discount < 0 ||
      (discountBps != null && (discountBps < 1 || discountBps > 10000)) ||
      taxRateBps < 0 ||
      taxRateBps > 10000) {
    throw const FormatException('Invalid quantity, price, or tax.');
  }
  final gross = _round(
    BigInt.from(unitPrice) * BigInt.from((quantity * 1000).round()),
    BigInt.from(1000),
  );
  if (gross > maxPosAmount) {
    throw const FormatException('The amount exceeds the register limit.');
  }
  final mode = taxRule?['tax_mode'] ?? taxMode;
  final hundred = BigInt.from(100);
  final rates = taxRule == null
      ? [
          (BigInt.from(taxRateBps), hundred),
          (BigInt.zero, BigInt.one),
          (BigInt.zero, BigInt.one),
        ]
      : [
          for (var i = 1; i <= 3; i++)
            _taxRate(taxRule['tax_${i}_rate'] as num),
        ];
  final afterDiscount = [
    for (var i = 1; i <= 3; i++)
      taxRule?['calculate_tax_${i}_after_discount'] ?? true,
  ];
  final parents = [
    <int>[],
    [if (taxRule?['calculate_tax_2_after_adding_tax_1'] == true) 0],
    [
      if (taxRule?['calculate_tax_3_after_adding_tax_1'] == true) 0,
      if (taxRule?['calculate_tax_3_after_adding_tax_2'] == true) 1,
    ],
  ];
  var subtotal = gross;
  var taxes = [0, 0, 0];
  int discountFor(int base) => discountBps == null
      ? discount
      : _round(
          BigInt.from(base) * BigInt.from(discountBps),
          BigInt.from(10000),
        );
  final int amountOff;
  if (mode == 'inclusive') {
    final scale =
        rates.fold(BigInt.one, (max, rate) => rate.$2 > max ? rate.$2 : max) *
        hundred;
    final base = scale.pow(3);
    List<BigInt> coefficients(bool discounted) {
      final parts = <BigInt>[];
      for (final (i, (numerator, denominator)) in rates.indexed) {
        final input = !discounted || afterDiscount[i] == true
            ? base
            : BigInt.zero;
        final prior = parents[i].fold(
          BigInt.zero,
          (sum, parent) => sum + parts[parent],
        );
        parts.add(
          (input + prior) *
              (numerator * (scale ~/ (denominator * hundred))) ~/
              scale,
        );
      }
      return parts;
    }

    List<int> extract(Iterable<BigInt> amounts, BigInt divisor) {
      var running = BigInt.zero;
      var prior = 0;
      return amounts.map((amount) {
        running += amount;
        final cumulative = _round(running, divisor);
        final part = cumulative - prior;
        prior = cumulative;
        return part;
      }).toList();
    }

    final shares = coefficients(false);
    final denominator = shares.fold(base, (sum, share) => sum + share);
    taxes = extract(
      shares.map((share) => BigInt.from(gross) * share),
      denominator,
    );
    subtotal = gross - taxes.reduce((sum, amount) => sum + amount);
    amountOff = discountFor(subtotal);
    if (amountOff > subtotal) {
      throw const DiscountExceedsSubtotal();
    }
    if (amountOff > 0) {
      final grossBase = BigInt.from(gross) * base;
      final discountBase = BigInt.from(amountOff) * denominator;
      final applied = discountBase > grossBase ? grossBase : discountBase;
      final reductions = coefficients(true);
      taxes = extract(
        shares.indexed.map(
          (pair) => grossBase * pair.$2 - applied * reductions[pair.$1],
        ),
        denominator * base,
      );
    }
  } else {
    amountOff = discountFor(subtotal);
    if (amountOff > subtotal) {
      throw const DiscountExceedsSubtotal();
    }
    if (mode == 'exclusive') {
      for (final (i, (numerator, denominator)) in rates.indexed) {
        final net = subtotal - (afterDiscount[i] == true ? amountOff : 0);
        final prior = parents[i].fold(0, (sum, parent) => sum + taxes[parent]);
        taxes[i] = _round(
          BigInt.from(net + prior) * numerator,
          denominator * hundred,
        );
      }
    } else if (mode != 'disabled') {
      throw const FormatException('Invalid tax setting.');
    }
  }
  return BillTotals(
    gross: gross,
    subtotal: subtotal,
    discount: amountOff,
    tax1: taxes[0],
    tax2: taxes[1],
    tax3: taxes[2],
    total: subtotal - amountOff + taxes.reduce((sum, amount) => sum + amount),
  );
}

int _units(String currency) => switch (currency) {
  'USD' => 100,
  'KHR' => 1,
  _ => throw const FormatException('Unsupported currency.'),
};

(BigInt, BigInt) _exchangeRatio(String exchangeRate) {
  final rate = RegExp(r'^(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$')
      .firstMatch(exchangeRate);
  if (rate == null) throw const FormatException('Invalid exchange rate.');
  final fraction = rate.group(2) ?? '';
  var numerator = BigInt.parse(rate.group(1)! + fraction);
  final scale = fraction.length - int.parse(rate.group(3) ?? '0');
  if (numerator <= BigInt.zero || scale.abs() > 308) {
    throw const FormatException('Invalid exchange rate.');
  }
  final denominator = scale > 0 ? BigInt.from(10).pow(scale) : BigInt.one;
  if (scale < 0) numerator *= BigInt.from(10).pow(-scale);
  return (numerator, denominator);
}

int secondaryToPrimary(int amount, String primary, String exchangeRate) {
  final (numerator, denominator) = _exchangeRatio(exchangeRate);
  final secondary = primary == 'USD' ? 'KHR' : 'USD';
  return _round(
    BigInt.from(amount) * BigInt.from(_units(primary)) * denominator,
    BigInt.from(_units(secondary)) * numerator,
  );
}

int primaryToSecondary(int amount, String primary, String exchangeRate) {
  final (numerator, denominator) = _exchangeRatio(exchangeRate);
  final secondary = primary == 'USD' ? 'KHR' : 'USD';
  return _round(
    BigInt.from(amount) * BigInt.from(_units(secondary)) * numerator,
    BigInt.from(_units(primary)) * denominator,
  );
}

String displayAmount(int minor, String currency) =>
    minor.toMinorCurrency(currency);

String displayDiscount(int minor, String currency, {int? rateBps}) {
  final amount = minor.toMinorCurrency(currency);
  if (rateBps == null) return amount;
  return '${displayDiscountPercent(rateBps)} ($amount)';
}

String displayDiscountPercent(int rateBps) {
  final rate = (rateBps / 100)
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'\.?0+$'), '');
  return '$rate%';
}

int? parseAmount(String input, String currency, {bool signed = false}) {
  final value = input.trim();
  final negative = value.startsWith('-');
  if (negative && !signed) return null;
  final digits = negative ? value.substring(1) : value;
  final int? amount;
  if (currency == 'KHR') {
    amount = RegExp(r'^\d+$').hasMatch(digits) ? int.tryParse(digits) : null;
  } else if (currency == 'USD') {
    final match = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(digits);
    if (match == null) return null;
    final whole = int.tryParse(match.group(1)!);
    if (whole == null || whole > maxPosAmount ~/ 100) return null;
    amount = whole * 100 + int.parse((match.group(2) ?? '').padRight(2, '0'));
  } else {
    return null;
  }
  if (amount == null || amount > maxPosAmount) return null;
  return negative ? -amount : amount;
}

List<String> paymentCurrencies(Json type) {
  final currency = type['currency'];
  if (currency is String) return [currency];
  // An offline register may still have a pre-migration payment snapshot.
  return (type['currencies'] as List?)?.whereType<String>().toList() ?? [];
}

bool paymentTypeAcceptsTip(Json type) =>
    const ['cash', 'card', 'qr'].contains(type['kind']);

bool paymentTypeRequiresCustomer(Json type) =>
    type['require_customer'] == true || type['require_customer'] == 1;

bool isNamedPaymentCustomer(Json? customer) =>
    customer != null &&
    customer['id'] is String &&
    !(customer['id'] as String).startsWith('walkin_') &&
    customer['is_walk_in'] != true &&
    customer['is_walk_in'] != 1;

void validateCheckoutPayments({
  required List<Json> entries,
  required List<Json> paymentTypes,
  required String primary,
  required String rate,
  required int billTotal,
  required int tip,
  int currencyRounding = 0,
  bool roundingEnabled = false,
}) {
  if (tip < 0 || tip > maxPosAmount - billTotal) {
    throw const FormatException('INVALID_TIP');
  }
  int total(List<Json> payments) => paymentTotal(
    entries: payments,
    paymentTypes: paymentTypes,
    primary: primary,
    rate: rate,
  );
  if (currencyRounding != 0 &&
      (!roundingEnabled ||
          currencyRounding !=
              currencyRoundingAdjustment(
                entries: entries,
                paymentTypes: paymentTypes,
                primary: primary,
                rate: rate,
                total: billTotal + tip,
              ))) {
    throw const FormatException('INVALID_CURRENCY_ROUNDING');
  }
  if (entries.length > 60 ||
      total(entries) != billTotal + tip + currencyRounding) {
    throw const FormatException('PAYMENT_TOTAL_MISMATCH');
  }
  if (tip == 0) return;
  final billOnlyTypes = {
    for (final type in paymentTypes)
      if (!paymentTypeAcceptsTip(type)) type['id'],
  };
  final billOnly = entries
      .where((entry) => billOnlyTypes.contains(entry['payment_type_id']))
      .toList();
  if (total(billOnly) > billTotal) {
    throw const FormatException('TIP_PAYMENT_REQUIRED');
  }
}

const currencyRoundingRule = 'cash_secondary_v1';

/// A single-currency cash payment of the rounded foreign-currency amount.
/// This is not a general payment tolerance. Mixed tenders and change are excluded.
int currencyRoundingAdjustment({
  required List<Json> entries,
  required List<Json> paymentTypes,
  required String primary,
  required String rate,
  required int total,
}) {
  if (total <= 0 ||
      total > maxPosAmount ||
      entries.isEmpty ||
      entries.length > 60) {
    return 0;
  }
  final secondary = primary == 'USD' ? 'KHR' : 'USD';
  if (entries.any(
    (entry) =>
        entry['currency'] != secondary ||
        (entry['entry_type'] ?? 'tender') != 'tender' ||
        !paymentTypes.any(
          (type) =>
              type['id'] == entry['payment_type_id'] &&
              type['kind'] == 'cash' &&
              paymentCurrencies(type).contains(secondary),
        ),
  )) {
    return 0;
  }
  final (net, _, _) = _paymentBalances(entries, paymentTypes);
  if (net[secondary] != primaryToSecondary(total, primary, rate)) return 0;
  return paymentTotal(
        entries: entries,
        paymentTypes: paymentTypes,
        primary: primary,
        rate: rate,
      ) -
      total;
}

int paymentTotal({
  required List<Json> entries,
  required List<Json> paymentTypes,
  required String primary,
  required String rate,
}) {
  final (net, _, _) = _paymentBalances(entries, paymentTypes);
  final secondary = primary == 'USD' ? 'KHR' : 'USD';
  return net[primary]! + _secondaryPaymentValue(net[secondary]!, primary, rate);
}

List<Json>? cashChangeEntries({
  required List<Json> entries,
  required List<Json> paymentTypes,
  required String primary,
  required String rate,
  required int total,
}) {
  final (net, cash, cashMethods) = _paymentBalances(entries, paymentTypes);
  final secondary = primary == 'USD' ? 'KHR' : 'USD';
  final secondaryNet = net[secondary]!;
  final secondaryPaid = _secondaryPaymentValue(secondaryNet, primary, rate);
  final excess = net[primary]! + secondaryPaid - total;
  if (excess <= 0) return const [];

  final primaryCash = cash[primary]!.clamp(0, maxPosAmount);
  var primaryChange = excess;
  var secondaryChange = 0;
  if (excess > primaryCash && cash[secondary]! > 0) {
    int reduction(int change) =>
        secondaryPaid -
        _secondaryPaymentValue(secondaryNet - change, primary, rate);

    // Convert the remaining tender together, matching checkout rounding.
    var low = 0;
    var high = cash[secondary]!.clamp(0, maxPosAmount);
    while (low < high) {
      final middle = (low + high + 1) ~/ 2;
      if (reduction(middle) <= excess) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    final covered = reduction(low);
    if (covered > 0) {
      secondaryChange = low;
      // Prefer the nominal exchange amount when both values settle exactly.
      try {
        final nominal = primaryToSecondary(excess, primary, rate).clamp(0, low);
        if (reduction(nominal) == covered) secondaryChange = nominal;
      } on FormatException {
        // The nominal conversion can exceed the per-payment limit.
      }
      primaryChange -= covered;
    }
  }
  if (primaryChange > primaryCash) return null;

  return [
    for (final (currency, amount) in [
      (primary, primaryChange),
      (secondary, secondaryChange),
    ])
      if (amount > 0)
        {
          'payment_type_id': cashMethods[currency],
          'currency': currency,
          'amount_minor': amount,
          'entry_type': 'change',
        },
  ];
}

int _secondaryPaymentValue(int amount, String primary, String rate) =>
    amount == 0 ? 0 : secondaryToPrimary(amount, primary, rate);

(Map<String, int>, Map<String, int>, Map<String, Object?>) _paymentBalances(
  List<Json> entries,
  List<Json> paymentTypes,
) {
  final byId = {for (final type in paymentTypes) type['id']: type};
  final net = {'USD': 0, 'KHR': 0};
  final cash = {'USD': 0, 'KHR': 0};
  final cashMethods = <String, Object?>{};
  for (final entry in entries) {
    final type = byId[entry['payment_type_id']];
    final currency = entry['currency'];
    final amount = entry['amount_minor'];
    final kind = entry['entry_type'] ?? 'tender';
    if (type == null ||
        !paymentCurrencies(type).contains(currency) ||
        !net.containsKey(currency) ||
        amount is! int ||
        amount < 1 ||
        amount > maxPosAmount ||
        (kind != 'tender' && kind != 'change') ||
        (kind == 'change' && type['kind'] != 'cash')) {
      throw const FormatException('Invalid payment.');
    }
    final signed = kind == 'change' ? -amount : amount;
    net[currency] = net[currency]! + signed;
    if (type['kind'] == 'cash') {
      cash[currency] = cash[currency]! + signed;
      if (kind == 'tender') cashMethods[currency] = entry['payment_type_id'];
    }
  }
  if (cash.values.any((amount) => amount < 0)) {
    throw const FormatException(
      'Change cannot exceed cash tendered in that currency.',
    );
  }
  return (net, cash, cashMethods);
}
