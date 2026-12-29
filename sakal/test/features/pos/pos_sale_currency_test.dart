import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/features/pos/data/pos_sale_currency.dart';

void main() {
  test('POS sells in base currency when the company setting is BASE', () {
    expect(posSaleCurrency({'base_currency': 'ZMW', 'local_currency': 'USD', 'cash_sale_currency': 'BASE'}), 'ZMW');
  });

  test('POS sells in local currency when the setting is LOCAL or missing', () {
    expect(posSaleCurrency({'base_currency': 'USD', 'local_currency': 'CDF', 'cash_sale_currency': 'LOCAL'}), 'CDF');
    expect(posSaleCurrency({'base_currency': 'USD', 'local_currency': 'CDF'}), 'CDF');
  });
}
