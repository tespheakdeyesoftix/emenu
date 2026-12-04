/// Currency presentation only. Storage remains USD cents and whole KHR riel.
class CurrencyFormatting {
  const CurrencyFormatting({
    this.mainCurrency = 'USD',
    this.secondaryCurrency = 'KHR',
    this.precision = const {'USD': 2, 'KHR': 0},
  });

  static CurrencyFormatting current = const CurrencyFormatting();

  final String mainCurrency;
  final String secondaryCurrency;
  final Map<String, int> precision;

  /// Called when the register loads or clears its cached backend context.
  static void configure(Map<String, dynamic>? business) {
    final main = business?['currency'] == 'KHR' ? 'KHR' : 'USD';
    final secondary = business?['secondary_currency'];
    final digits = <String, int>{'USD': 2, 'KHR': 0};
    final supplied = business?['currency_precision'];
    if (supplied is Map) {
      for (final code in digits.keys.toList()) {
        final value = supplied[code];
        if (value is int && value >= 0 && value <= 6) digits[code] = value;
      }
    }
    current = CurrencyFormatting(
      mainCurrency: main,
      secondaryCurrency:
          (secondary == 'USD' || secondary == 'KHR') && secondary != main
          ? secondary as String
          : main == 'USD'
          ? 'KHR'
          : 'USD',
      precision: Map.unmodifiable(digits),
    );
  }

  String _code(String? currency) {
    final code = (currency ?? mainCurrency).toUpperCase();
    if (code != 'USD' && code != 'KHR') {
      throw ArgumentError.value(currency, 'currency', 'Unsupported currency');
    }
    return code;
  }

  /// Formats major units; it does not perform exchange-rate conversion.
  String format(num amount, [String? currency]) {
    if (!amount.isFinite) {
      throw ArgumentError.value(amount, 'amount', 'Must be finite');
    }
    final code = _code(currency);
    // Parse the decimal representation to avoid binary floating-point rounding
    // errors (for example, 1.005 rounded to two decimal places).
    final parts = RegExp(r'^(-?)(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$')
        .firstMatch(amount.toString())!;
    final fraction = parts.group(3) ?? '';
    var value = BigInt.parse(parts.group(2)! + fraction);
    if (parts.group(1) == '-') value = -value;
    final scale = fraction.length - int.parse(parts.group(4) ?? '0');
    return _formatScaled(value, scale, code);
  }

  /// Formats persisted POS amounts without changing their storage precision.
  String formatMinor(int amount, [String? currency]) {
    final code = _code(currency);
    return _formatScaled(BigInt.from(amount), code == 'USD' ? 2 : 0, code);
  }

  String _formatScaled(BigInt amount, int scale, String code) {
    final digits = precision[code] ?? (code == 'USD' ? 2 : 0);
    final shift = digits - scale;
    var value = amount.abs();
    if (shift >= 0) {
      value *= BigInt.from(10).pow(shift);
    } else {
      final divisor = BigInt.from(10).pow(-shift);
      value = (value + divisor ~/ BigInt.two) ~/ divisor;
    }
    final raw = value.toString().padLeft(digits + 1, '0');
    final whole = raw
        .substring(0, raw.length - digits)
        .replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+$)'),
          (match) => '${match[1]},',
        );
    final decimal = digits == 0 ? '' : '.${raw.substring(raw.length - digits)}';
    final sign = amount.isNegative && value != BigInt.zero ? '-' : '';
    return code == 'USD' ? '$sign\$$whole$decimal' : '$sign$whole$decimal ៛';
  }
}

extension CurrencyAmount on num {
  /// Major units: `2000.toCurrency('USD')` is `$2,000.00`.
  /// Without a currency, uses the active register's main currency.
  String toCurrency([String? currency]) =>
      CurrencyFormatting.current.format(this, currency);

  /// Formats an amount already expressed in the secondary currency.
  /// Convert the amount separately before calling this method.
  String toSecondCurrency() => CurrencyFormatting.current.format(
    this,
    CurrencyFormatting.current.secondaryCurrency,
  );
}

extension MinorCurrencyAmount on int {
  /// Stored POS units: `2000.toMinorCurrency('USD')` is `$20.00`.
  String toMinorCurrency([String? currency]) =>
      CurrencyFormatting.current.formatMinor(this, currency);
}

(BigInt, BigInt) exchangeRateRatio(String value) {
  final match = RegExp(r'^(\d+)(?:\.(\d+))?(?:[eE]([+-]?\d+))?$')
      .firstMatch(value);
  if (match == null) throw const FormatException('Invalid exchange rate.');
  final fraction = match[2] ?? '';
  final exponent = int.tryParse(match[3] ?? '0');
  var numerator = BigInt.parse(match[1]! + fraction);
  if (exponent == null ||
      numerator <= BigInt.zero ||
      exponent < fraction.length - 308 ||
      exponent > fraction.length + 308) {
    throw const FormatException('Invalid exchange rate.');
  }
  final scale = fraction.length - exponent;
  if (scale < 0) numerator *= BigInt.from(10).pow(-scale);
  return (numerator, scale > 0 ? BigInt.from(10).pow(scale) : BigInt.one);
}

/// Display the direction whose quoted amount is at least one. Only the label
/// is rounded. Bills and payments use the original rate in its saved direction.
String? exchangeRateLabel(String rate, String base) {
  final (BigInt numerator, BigInt denominator) ratio;
  try {
    ratio = exchangeRateRatio(rate);
  } on FormatException {
    return null;
  }
  final (numerator, denominator) = ratio;
  final reverse = numerator < denominator;
  final (top, bottom) = reverse
      ? (denominator, numerator)
      : (numerator, denominator);
  final rounded = (top * BigInt.from(1000000) + bottom ~/ BigInt.two) ~/ bottom;
  final digits = rounded.toString().padLeft(7, '0');
  final whole = digits
      .substring(0, digits.length - 6)
      .replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (match) => '${match[1]},',
      );
  final fraction = digits
      .substring(digits.length - 6)
      .replaceFirst(RegExp(r'0+$'), '');
  final amount = fraction.isEmpty ? whole : '$whole.$fraction';
  final secondary = base == 'USD' ? 'KHR' : 'USD';
  return reverse
      ? '1 $secondary = $amount $base'
      : '1 $base = $amount $secondary';
}
