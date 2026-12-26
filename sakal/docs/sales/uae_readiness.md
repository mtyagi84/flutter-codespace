Status: Assessment — 2026-12-26. No product work started.

# Is LiteLink ERP ready for the UAE?

**Short answer: not yet for VAT-registered businesses; possible for small shops after a short product pass.
Recommended as phase 2, after Zambia and DRC.**

## What already works for the UAE

- UAE is a registration country (+971 phone format), and AED can be set up as a currency.
- POS, inventory, purchase, sales and finance; multi-currency; multi-shop with shop-level isolation; barcode
  and batch/expiry; cash transfers between locations.

## Gaps

| Gap | Why it matters in the UAE | Size |
|---|---|---|
| No UAE starter kit (chart of accounts + 5% VAT, tax groups, account links) | Registration offers only INDIAN, OHADA and ZAMBIA kits; a UAE company would start with the wrong setup | Small — same pattern as the Zambia kit (migrations 180–183) |
| No FTA-format tax invoice | A VAT tax invoice must show the supplier's TRN, the words "Tax Invoice", and VAT per line and in total | Small — one print template plus a TRN field on the company and customer |
| No Arabic, no right-to-left layout | Many UAE customers expect Arabic on invoices at least; the app has no translation layer at all | Large — building the translation layer also gives the French interface DRC needs |
| No e-invoicing | UAE e-invoicing runs on Peppol through an Accredited Service Provider (ASP) | Medium — an ASP integration, partner-dependent |

## UAE e-invoicing timeline (from FTA/MoF announcements as reported in Feb–Apr 2026; confirm on mof.gov.ae)

- From 1 July 2026: voluntary.
- Businesses with revenue of AED 50 million or more: appoint an ASP by 30 Oct 2026 (originally 31 Jul 2026);
  mandatory from 1 Jan 2027.
- Everyone else: appoint an ASP by 31 Mar 2027; mandatory from 1 Jul 2027.
- Government entities (B2G): from 1 Oct 2027.
- Reported penalty for not appointing an ASP: AED 5,000 per month.

So any UAE offer to VAT-registered businesses needs an ASP integration in place before mid-2027.

## Market note

The UAE is crowded (Zoho Books, Tally, Odoo, Focus, Sage, and many local resellers), and connectivity is good, so
LiteLink's offline-first strength matters less there than in Zambia and DRC. Possible angles: multi-branch retail
and trading companies with operations in Africa (the same USD + local-currency, multi-entity setup), or retailers
who want POS + stock + VAT in one low-cost system.

## Recommended order

1. Build the translation layer once — French first (DRC benefits now), Arabic second.
2. UAE starter kit + FTA tax-invoice template (small).
3. Choose an ASP partner and integrate Peppol e-invoicing (needed by July 2027).
4. Then pilot with 2–3 UAE businesses through your own network.
