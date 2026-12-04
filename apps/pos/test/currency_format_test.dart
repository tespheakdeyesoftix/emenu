import 'package:drift/native.dart';
import 'package:emenu_pos/core/pricing.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/global.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => CurrencyFormatting.configure(null));

  test('exchange quotes use the larger direction without losing the saved rate', () {
    expect(exchangeRateLabel('0.00025', 'KHR'), '1 USD = 4,000 KHR');
    expect(exchangeRateLabel('2.483238142537869e-4', 'KHR'), '1 USD = 4,027 KHR');
    expect(exchangeRateLabel('4000.50', 'USD'), '1 USD = 4,000.5 KHR');
    expect(exchangeRateLabel('1.000', 'KHR'), '1 KHR = 1 USD');
    expect(exchangeRateLabel('0.3', 'USD'), '1 KHR = 3.333333 USD');
    expect(exchangeRateLabel('1e-9', 'KHR'), '1 USD = 1,000,000,000 KHR');
    for (final invalid in ['0', '-1', 'NaN', '1e99999999999999999999']) {
      expect(exchangeRateLabel(invalid, 'KHR'), isNull);
    }
  });

  test(
    'major currency extensions group thousands and use currency precision',
    () {
      expect(2000.toCurrency(), r'$2,000.00');
      expect(90000.toCurrency('USD'), r'$90,000.00');
      expect(359976000.toCurrency('KHR'), '359,976,000 ៛');
      expect(24000.toSecondCurrency(), '24,000 ៛');
      expect((-2000.5).toCurrency('USD'), r'-$2,000.50');
      expect((-2000).toCurrency('KHR'), '-2,000 ៛');
      expect(0.toCurrency('USD'), r'$0.00');
      expect(0.toCurrency('KHR'), '0 ៛');
    },
  );

  test('minor amounts keep the existing storage scale', () {
    expect(2000.toMinorCurrency('USD'), r'$20.00');
    expect(displayAmount(200000, 'USD'), r'$2,000.00');
    expect(displayAmount(2000, 'KHR'), '2,000 ៛');
    expect(displayAmount(maxPosAmount, 'USD'), r'$1,000,000,000.00');
    expect(displayAmount(maxPosAmount, 'KHR'), '100,000,000,000 ៛');
  });

  test('rounding uses decimal values and suppresses negative zero', () {
    expect(1.005.toCurrency('USD'), r'$1.01');
    expect((-1.005).toCurrency('USD'), r'-$1.01');
    expect(999.999.toCurrency('USD'), r'$1,000.00');
    expect((-0.001).toCurrency('USD'), r'$0.00');
    expect(1e-7.toCurrency('USD'), r'$0.00');
    expect(1e21.toCurrency('USD'), r'$1,000,000,000,000,000,000,000.00');
    expect(() => double.nan.toCurrency(), throwsArgumentError);
    expect(() => 20.toCurrency('EUR'), throwsArgumentError);
  });

  test('backend precision changes display without rescaling stored money', () {
    CurrencyFormatting.configure({
      'currency': 'KHR',
      'secondary_currency': 'USD',
      'currency_precision': {'USD': 3, 'KHR': 2},
    });
    expect(2000.toCurrency(), '2,000.00 ៛');
    expect(2000.toSecondCurrency(), r'$2,000.000');
    expect(displayAmount(123, 'USD'), r'$1.230');
    expect(displayAmount(123, 'KHR'), '123.00 ៛');
  });

  test('old or malformed settings fall back independently and reset', () {
    CurrencyFormatting.configure({
      'currency': 'KHR',
      'currency_precision': {'USD': -1, 'KHR': 9},
    });
    expect(2000.toCurrency(), '2,000 ៛');
    expect(2000.toSecondCurrency(), r'$2,000.00');
    CurrencyFormatting.configure(null);
    expect(2000.toCurrency(), r'$2,000.00');
    expect(2000.toSecondCurrency(), '2,000 ៛');
  });

  test(
    'register snapshot registers and clears global currency settings',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final register = RegisterController(database);
      register.applyProfileSnapshot({
        'context': {
          'business': {
            'currency': 'KHR',
            'secondary_currency': 'USD',
            'currency_precision': {'USD': 3, 'KHR': 0},
          },
          'profile': {
            'config': {'table_mode': 'disabled'},
          },
        },
      });
      expect(2000.toCurrency(), '2,000 ៛');
      expect(2000.toSecondCurrency(), r'$2,000.000');
      register.applyProfileSnapshot(null);
      expect(2000.toCurrency(), r'$2,000.00');
    },
  );
}
