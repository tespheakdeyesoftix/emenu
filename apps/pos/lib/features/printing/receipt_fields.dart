import 'package:timezone/timezone.dart' as tz;

import '../../core/currency_format.dart';
import '../../core/pos_api.dart';
import '../../core/pricing.dart' show displayDiscountPercent, primaryToSecondary;
import '../../core/sale_item_grouping.dart' show groupSaleItems;
import 'receipt_data.dart';
import 'receipt_bill_info.dart';

class ReceiptFields {
  ReceiptFields(this.data, this.layout);
  final ReceiptData data;
  final Json layout;

  List<Json> groupedProducts() => groupSaleItems(
    jsonRows(data.value['products']),
    language: layout['product_language'] as String?,
  );
  Iterable<Json> repeatedScopes(String source, Json scope) sync* {
    final rows = switch (source) {
      'taxes' => data.taxLines,
      'discounts' => data.discountLines(
        productLabel: format('business.summary_discount', scope),
        billLabel: format('business.summary_billDiscount', scope),
      ),
      _ => jsonRows(data.value[source]),
    };
    final key = switch (source) {
      'taxes' => 'tax',
      'discounts' => 'discount_line',
      'payments' => 'payment',
      _ => 'product',
    };
    for (final row in rows) {
      yield {...scope, key: row};
    }
  }

  Iterable<({Json style, String separator, String text})> descriptionParts(
    List<Json> parts,
    Json scope,
  ) sync* {
    var first = true;
    var previousInline = false;
    for (final part
        in parts.isEmpty
            ? const <Json>[
                {'field': 'name'},
              ]
            : parts) {
      if (part['when'] == 'is_free' && raw('product.is_free', scope) != true) {
        continue;
      }
      final value = part['text'] is String
          ? interpolate(part['text'] as String, scope)
          : format(part['field'] as String, scope);
      if (value.isEmpty ||
          value.trim().toLowerCase() ==
              (part['hide_if'] as String?)?.trim().toLowerCase()) {
        continue;
      }
      final inline = part['inline'] == true;
      yield (
        style: part,
        separator: first
            ? ''
            : inline && previousInline
            ? ' '
            : '\n',
        text: "${part['prefix'] ?? ''}$value",
      );
      first = false;
      previousInline = inline;
    }
  }

  static const aliases = {
    'sale.subtotal': 'sale.subtotal_minor',
    'sale.tax': 'sale.tax_minor',
    'tax.amount': 'tax.amount_minor',
    'discount_line.amount': 'discount_line.amount_minor',
    'sale.tip': 'sale.tip_minor',
    'sale.currency_rounding': 'sale.currency_rounding_minor',
    'sale.payable': 'sale.payable_minor',
    'sale.discount': 'sale.discount_minor',
    'sale.total': 'sale.total_minor',
    'payment.amount': 'payment.amount_minor',
    'price': 'product.unit_price_minor',
    'discount': 'product.discount_minor',
    'amount': 'product.total_minor',
  };

  Object? raw(String path, [Json scope = const {}]) {
    if (path == 'name' && ['en', 'km'].contains(layout['product_language'])) {
      final translated = (scope['product'] as Map?)?['name_${layout['product_language']}'];
      if (translated is String && translated.trim().isNotEmpty) return translated;
    }
    if (path.startsWith('summary.')) return currencySummary[path];
    final normalized = switch (path) {
      'quantity' => 'product.quantity',
      'code' => 'product.product_code',
      'name' => 'product.product_name',
      'portion' => 'product.portion_name',
      'note' => 'product.note',
      'modifiers' => 'product.modifiers',
      _ => aliases[path] ?? path,
    };
    Object? current = {
      ...data.value,
      ...scope,
      'business': {
        ...jsonObject(data.value['business'] ?? {}),
        ...jsonObject(layout['business'] ?? {}),
      },
    };
    for (final part in normalized.split('.')) {
      if (current is! Map) return null;
      current = current[part];
    }
    return current;
  }

  late final currencyFormatter = CurrencyFormatting(
    precision: {
      for (final code in ['USD', 'KHR'])
        if ((data.value['business'] as Map?)?['currency_precision']
            case final Map digits)
          if (digits[code] case final int n when n >= 0 && n <= 6) code: n,
    },
  );

  // Reprints use the rate captured with the order, including when the register
  // has since switched profiles. Older receipts may have no recorded rate.
  late final Map<String, String> currencySummary = _currencySummary();

  Map<String, String> _currencySummary() {
    final main = data.currency;
    final secondary = main == 'USD' ? 'KHR' : 'USD';
    final label = exchangeRateLabel(data.exchangeRate, main);
    if (label == null) return {};
    final payable = data.sale['payable_minor'];
    try {
      final converted = payable is int
          ? primaryToSecondary(payable, main, data.exchangeRate)
          : null;
      return {
        'summary.secondary_currency': secondary,
        if (converted != null)
          'summary.secondary_total': currencyFormatter.formatMinor(
            converted,
            secondary,
          ),
        // Existing saved receipt layouts use either of these field names.
        'summary.rate_in_secondary': label,
        'summary.rate_in_main': label,
      };
    } on FormatException {
      return {};
    }
  }

  bool visible(Json block, Json scope) {
    if (block['when_present'] case final String field) {
      final value = raw(field, scope);
      if (value == null || value == false || value == 0 || value == '') {
        return false;
      }
    }
    if (block['when'] case final Map condition) {
      final actual = raw(condition['field'] as String, scope);
      final expected = condition['value'];
      final operator = condition['operator'];
      if (expected is String) {
        return actual is String &&
            switch (operator) {
              '==' => actual == expected,
              '!=' => actual != expected,
              _ => false,
            };
      }
      final number = actual is num
          ? actual
          : actual is String
          ? num.tryParse(actual)
          : null;
      if (number == null || !number.isFinite || expected is! num) return false;
      return switch (operator) {
        '==' => number == expected,
        '!=' => number != expected,
        '>' => number > expected,
        '>=' => number >= expected,
        '<' => number < expected,
        '<=' => number <= expected,
        _ => false,
      };
    }
    return true;
  }

  String interpolate(String text, Json scope) => text.replaceAllMapped(
    RegExp(r'\{\{\s*([\w.]+)\s*\}\}'),
    (match) => format(match[1]!, scope),
  );

  String format(String field, [Json scope = const {}]) {
    final rateCurrencyField = switch (field) {
      'sale.secondary_exchange_rate' => 'sale.currency',
      'business.secondary_exchange_rate' => 'business.currency',
      'cashier_shift.exchange_rate' => 'cashier_shift.base_currency',
      _ => null,
    };
    if (rateCurrencyField != null) {
      final base = raw(rateCurrencyField, scope);
      if (base != 'USD' && base != 'KHR') return '';
      return exchangeRateLabel(raw(field, scope).toString(), base as String) ?? '';
    }
    if (field == 'product.modifier_details') {
      return ticketModifierText(raw('modifiers', scope),
          layout['product_language'] == 'en' ? 'en' : 'km');
    }
    if (field == 'portion') {
      return ticketPortionName(raw(field, scope)?.toString());
    }
    if (field == 'discount' || field == 'product.discount_detail') {
      final rate = raw('product.discount_bps', scope);
      final percent = rate is int && rate > 0 && rate <= 10000
          ? displayDiscountPercent(rate)
          : null;
      if (field == 'product.discount_detail') {
        final amount = raw('product.discount_minor', scope) as int? ?? 0;
        if (amount == 0 && percent == null) return '';
        final money = currencyFormatter.formatMinor(amount, data.currency);
        return percent == null ? ': $money' : '($percent): $money';
      }
      if (percent != null) return percent;
    }
    final value = raw(field, scope);
    if (value == null) return '';
    if (value is List) {
      return value
          .map(
            (row) => row is Map
                ? row['label_km'] ??
                      row['label_en'] ??
                      row['label'] ??
                      row['name'] ??
                      ''
                : row,
          )
          .where((value) => value.toString().isNotEmpty)
          .join(', ');
    }
    final datePattern = layout['date_format'];
    if (field == 'bill.time_in' || field == 'bill.time_out') {
      return date(
        value.toString(),
        datePattern is String ? datePattern : 'HH:mm',
      );
    }
    if (field == 'bill.date' &&
        datePattern == null &&
        DateTime.tryParse(value.toString()) != null) {
      return date(value.toString(), 'DD MMM [·] HH:mm');
    }
    if (datePattern is String &&
        (field == 'bill.date' ||
            RegExp(r'(_at|\.business_date|\.posting_date)$').hasMatch(field))) {
      return date(value.toString(), datePattern);
    }
    final amountField = aliases[field] ?? field;
    final monetary =
        aliases.containsKey(field) ||
        RegExp(
          r'(_minor|\.tax_[123]_amount|\.total_tax_amount|\.total_amount)$',
        ).hasMatch(amountField);
    if (monetary && value is num) {
      final from = field.startsWith('payment.')
          ? ((scope['payment'] as Map?)?['currency'] as String? ??
                data.currency)
          : data.currency;
      if (layout['currency_format'] case final String mask) {
        return money(value.round(), from, mask);
      }
      if (field == 'price' || field == 'amount' || field == 'discount') {
        // HTML table aliases are major-unit numbers, without currency symbols.
        return money(value.round(), from, from == 'USD' ? '#,##0.00' : '#,##0');
      }
      if (aliases.containsKey(field)) {
        return currencyFormatter.formatMinor(value.round(), from);
      }
    }
    return value.toString();
  }

  String billCellValue(BillInfoCell cell, Json scope) {
    final path = cell.field.path;
    final value = raw(path, scope);
    if (value == null) return '';
    final pattern = cell.format.datePattern;
    if (pattern != null) return date(value.toString(), pattern);
    final formatted = format(path, scope);
    switch (cell.format) {
      case BillValueFormat.amountOnly:
      case BillValueFormat.currencyCode:
        final number = formatted
            .replaceAll(r'$', '')
            .replaceAll('៛', '')
            .trim();
        return cell.format == BillValueFormat.currencyCode
            ? '${data.currency} $number'
            : number;
      case BillValueFormat.grouped:
        return formatted.replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+$)'),
          (match) => '${match[1]},',
        );
      default:
        return formatted;
    }
  }

  String money(int minor, String from, String pattern) {
    if (pattern == 'USD') pattern = r'$#,##0.00';
    if (pattern == 'KHR') pattern = '#,##0 ៛';
    final match = RegExp(
      r'^((?:USD|KHR|\$|៛)? *)([#,0]+)(?:\.([0#]+))?( *(?:USD|KHR|\$|៛)?)$',
    ).firstMatch(pattern);
    if (match == null) throw const FormatException('receipt_invalid_layout');
    final prefix = match[1]!,
        integer = match[2]!,
        fraction = match[3] ?? '',
        suffix = match[4]!;
    final symbol = (prefix + suffix).trim();
    final target = symbol == r'$' || symbol == 'USD'
        ? 'USD'
        : symbol.isEmpty
        ? from
        : 'KHR';
    var numerator = BigInt.from(minor.abs());
    var denominator = BigInt.from(from == 'USD' ? 100 : 1);
    if (target != from) {
      try {
        final (rateNumerator, rateDenominator) =
            exchangeRateRatio(data.exchangeRate);
        numerator *= from == data.currency ? rateNumerator : rateDenominator;
        denominator *= from == data.currency ? rateDenominator : rateNumerator;
      } on FormatException {
        throw const FormatException('receipt_invalid_exchange_rate');
      }
    }
    // Round once at the template's display precision, after currency conversion.
    final rounded =
        (numerator * BigInt.from(10).pow(fraction.length) +
            denominator ~/ BigInt.two) ~/
        denominator;
    final digits = rounded.toString().padLeft(fraction.length + 1, '0');
    var whole = digits
        .substring(0, digits.length - fraction.length)
        .padLeft(integer.replaceAll(RegExp(r'[^0]'), '').length, '0');
    if (integer.contains(',')) {
      whole = whole.replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (m) => '${m[1]},',
      );
    }
    var decimal = fraction.isEmpty
        ? ''
        : digits.substring(digits.length - fraction.length);
    final requiredDigits = fraction.replaceAll('#', '').length;
    while (decimal.length > requiredDigits && decimal.endsWith('0')) {
      decimal = decimal.substring(0, decimal.length - 1);
    }
    return '${minor < 0 && rounded != BigInt.zero ? '-' : ''}$prefix$whole${decimal.isEmpty ? '' : '.$decimal'}$suffix';
  }

  String date(String input, String pattern) {
    final parsed = DateTime.tryParse(input);
    if (parsed == null) return '';
    final zoneName =
        (data.value['business'] as Map?)?['timezone'] as String? ?? 'UTC';
    final zone = tz.getLocation(zoneName);
    final calendar = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(input);
    final value = calendar
        ? tz.TZDateTime(zone, parsed.year, parsed.month, parsed.day)
        : tz.TZDateTime.from(
            DateTime.parse(
              input.endsWith('Z') || RegExp(r'[+-]\d\d:\d\d$').hasMatch(input)
                  ? input
                  : '${input}Z',
            ),
            zone,
          );
    String two(int n) => '$n'.padLeft(2, '0');
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final offset = value.timeZoneOffset;
    final offsetText =
        '${offset.isNegative ? '-' : '+'}${two(offset.inHours.abs())}:${two(offset.inMinutes.abs() % 60)}';
    final tokens = <String, String>{
      'YYYY': '${value.year}',
      'YY': two(value.year % 100),
      'MMMM': months[value.month - 1],
      'MMM': months[value.month - 1].substring(0, 3),
      'MM': two(value.month),
      'M': '${value.month}',
      'DD': two(value.day),
      'D': '${value.day}',
      'dddd': days[value.weekday - 1],
      'ddd': days[value.weekday - 1].substring(0, 3),
      'dd': days[value.weekday - 1].substring(0, 2),
      'd': '${value.weekday % 7}',
      'HH': two(value.hour),
      'H': '${value.hour}',
      'hh': two(value.hour % 12 == 0 ? 12 : value.hour % 12),
      'h': '${value.hour % 12 == 0 ? 12 : value.hour % 12}',
      'mm': two(value.minute),
      'm': '${value.minute}',
      'ss': two(value.second),
      's': '${value.second}',
      'SSS': '${value.millisecond}'.padLeft(3, '0'),
      'A': value.hour < 12 ? 'AM' : 'PM',
      'a': value.hour < 12 ? 'am' : 'pm',
      'Z': offsetText,
      'ZZ': offsetText.replaceAll(':', ''),
    };
    return pattern.replaceAllMapped(
      RegExp(
        r'\[[^\[\]]*\]|YYYY|YY|MMMM|MMM|MM|M|DD|D|dddd|ddd|dd|d|HH|H|hh|h|mm|m|ss|s|SSS|ZZ|Z|A|a',
      ),
      (match) => match[0]!.startsWith('[')
          ? match[0]!.substring(1, match[0]!.length - 1)
          : tokens[match[0]]!,
    );
  }
}
