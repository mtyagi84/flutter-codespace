/// Columns to select from `ric_companies` for [posSaleCurrency].
const posSaleCurrencyColumns = 'base_currency,local_currency,cash_sale_currency';

/// The currency every POS sale is raised in: the company's Cash Sale Currency
/// setting (`ric_companies.cash_sale_currency`, migration 251) — base when
/// 'BASE', otherwise local.
String posSaleCurrency(Map<String, dynamic> company) => company['cash_sale_currency'] == 'BASE'
    ? company['base_currency'] as String? ?? ''
    : company['local_currency'] as String? ?? '';
