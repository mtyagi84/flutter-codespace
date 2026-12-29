Status: Implemented 2026-12-29 (migration 252 + POS screens). Not yet click-tested in a browser.

# POS follows the company "Cash Sales in Base Currency" setting

## Context
Migration 251 added `ric_companies.cash_sale_currency` (BASE | LOCAL) and Quick Invoice follows it. POS still
assumed invoice currency = local currency everywhere. The user decided POS must follow the same setting
(2026-12-28): DRC books in USD but invoices in CDF (LOCAL); Zambia books and invoices in ZMW (BASE).

## Design
- POS resolves one **sale currency** at start-up: base when `cash_sale_currency = 'BASE'`, else local. It is the
  invoice currency of every POS sale (cash and credit), the price-list target currency, the currency every total
  and tender is shown/converted in, and the default cash tender.
- **Where the collected cash is recorded**: sale currency = local → `collected_amount_local` (unchanged);
  sale currency = base (and base ≠ local) → `collected_amount_base`. The base leg posts to the cashier's
  Quick Invoice Setup **Base Cash Account**, the local leg to the Local Cash Account — the drawer that actually
  holds those notes.
- **Tender lines** (`rid_pos_tender_lines`): `amount`/`currency_id` unchanged; `rate_to_local`/`amount_local`
  now hold the true local-currency value (tender → sale currency → local), keeping the column meaning correct
  when the sale currency isn't local.
- **POS Return** refunds into the same leg the invoice collected in (`refund_amount_base` for a base-currency
  cash sale), so the existing per-leg refund cap in `fn_approve_sales_return` applies unchanged.
- **Minimum selling price** (`rim_products.min_selling_price`, base currency) is converted into the sale
  currency before comparing — previously compared raw against a local-currency rate.

## Database — migration 252 (rebuilt from the LIVE function definitions, not older migration files)
- `fn_approve_sales_invoice`: the shift-deferred GL path (221) also covers a 100%-cash POS sale collected in
  base currency (`collected_amount_base >= grand_total`, invoice currency = base); its Cash DR goes to the base
  cash account. Without this, base sales would post per-invoice vouchers instead of consolidating at shift close.
- `fn_close_pos_shift`: expected cash for the base currency includes `collected_amount_base` of cash sales with no
  tender lines (mirrors the existing local-currency rule).

## Flutter
`pos_new_sale_screen.dart` (sale currency + tender maths + payload), `pos_payment_checkout_screen.dart`,
`pos_browse_products_screen.dart`, `pos_price_check_screen.dart`, `pos_reports_screen.dart`,
`pos_return_screen.dart`, plus `posSaleCurrency` helper.

## Not changed
Shift opening float / denomination counts / cash movements are already per currency. GL consolidation at shift
close groups by each line's own currency. Existing LOCAL companies behave exactly as before.

## Verification
flutter analyze + full test suite; apply 252 on the dev DB; DB test on Hardware Busniess (BASE, ZMW/USD):
POS cash sale saved+approved → invoice in ZMW, `collected_amount_base` set, deferred GL; close shift → expected
ZMW cash includes the sale, consolidated SLS voucher posts the base cash account.
