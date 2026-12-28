# Mobile-friendly work — QA review and advice (2026-12-28)

Status: review of commits `1a5a941` (phone sign-in, Home, navigation, Quick Invoice) and `dc03deb` (phone GRN,
product search picker, camera barcode scanning). Written for the Claude Code session continuing the mobile work.

## Verdict: good direction — keep going

- **No business logic changed.** No SQL/backend files touched. Phone Quick Invoice and GRN call the same
  `_saveAndApprove` / `_saveDraft` / approve paths as desktop; no new posting, totals or payload code.
- Data-layer changes are additive (optional `lookup` param on `getProductsForPicker`; null = old behaviour).
- Phone screens reuse the desktop line builders (`_buildLineTile`, `_batchSerialError`), so Pack/Loose Qty,
  Barcode gating and batch/serial validation are inherited rather than re-implemented. Keep doing this.
- Real improvements: GRN draft resume now restores `matchedBarcode` + `convFactorLocked`; Quick Invoice clears a
  stale scanned barcode when the product changes; phone save goes through a mandatory review step.
- `flutter analyze` clean; full suite 674 pass. The 9 non-backend failures (Opening Stock ×6, Purchase Return ×2,
  Product Flag Types ×1) pre-date this work. The 46 `test/backend/*` failures only need DB credentials.

## Flags — please address

1. **Offline on the APK has never been tested, and the user reports nothing works offline except login.**
   This is the top priority before adding more phone screens — offline is one of the three non-negotiable pillars.
   On a real Android device: opt-in offline login → Offline Data sync of masters → Quick Invoice Direct (cash and
   credit) offline → GRN offline → reconnect and confirm the queue syncs (PENDING → SYNCED). Check every new code
   path for `kIsWeb` guards around Drift and for network-only providers (e.g. `baseCurrencyProvider`,
   `localCurrencyProvider` and the new `cashSaleCurrencyProvider` all call PostgREST directly and will fail
   offline — Quick Invoice falls back to local currency for the last one, but the first two may block the form).
2. **Camera barcode on web loads ZXing from a CDN** (`mobile_scanner` web pulls from unpkg/jsdelivr). Violates the
   "no external CDN" rule and fails offline. Bundle the script under `web/` and call
   `MobileScannerPlatform.instance.setBarcodeLibraryScriptUrl(...)` (or the equivalent in `mobile_scanner` 7.x)
   at startup. Android/iOS are unaffected.
3. **Tablets get the phone layout.** `TouchLayoutScope` makes `Responsive.isMobile` true on every Android/iOS
   device and on touch tablets in a browser, for Home / Quick Invoice / GRN — even a 12" tablet. Confirm with the
   user; suggest width-based (phone layout below ~840 px only).
4. **CLAUDE.md divergence — line items.** The phone invoice/GRN line UI replaces the mandated `SakalLineItemCard`
   mobile pattern. Fine if this is the new mobile design, but then update CLAUDE.md's "Line-items grid" section
   (and its self-check) so future screens follow one rule.
5. **GRN phone has an "approve only after saving changes" guard that desktop lacks.** Either add the same guard to
   desktop or document why it is phone-only.
6. **Generated plugin files.** Adding `mobile_scanner` changed `macos/Flutter/GeneratedPluginRegistrant.swift`
   but it was not committed (fixed in `7daaa20`). After adding a plugin, run `flutter pub get` and commit every
   generated registrant.
7. **Phone action buttons.** Desktop now has Save/Approve in the TopBar on every screen (swept 2026-12-28 — see
   CLAUDE.md "Screen header"). Phones keep them in the body by design. Each phone screen currently builds its own
   bottom/fixed action area; consider one shared widget (e.g. `SakalPhoneActionBar`) so every phone entry screen
   behaves the same (sticky bottom, hides with keyboard, safe-area aware).

## Changes on main since your last push — pull before continuing

- `7daaa20` — migration 251 `ric_companies.cash_sale_currency` (BASE|LOCAL) + `cashSaleCurrencyProvider`; Quick
  Invoice cash sales follow it. Cash collection must equal the invoice total (local + base + bank converted)
  within ±0.25 — over- and under-collection blocked. Any phone sale screen must keep going through
  `_saveAndApprove` so it gets this check.
- Desktop TopBar action-button sweep (Product, Price Master, Bank Statement, Customer/Supplier, User Location
  Access, Template Designer, Company, Backdated Control, Quick Invoice Setup, Consumption Areas). Each screen's
  `buildScreenHeader()` gates the TopBar buttons on `!Responsive.isMobile(context)` and the body row on
  `isMobile` — when you make one of these screens phone-friendly, the phone branch is the body row.

## Before calling a phone screen done

Run CLAUDE.md's mandatory self-checks on the phone file too (Row/Column layout, Pack/Loose/Barcode/Batch-Serial,
resume-a-draft), add a widget test at 320/390 px widths (the existing phone tests are a good template), and test
it offline on the device.
