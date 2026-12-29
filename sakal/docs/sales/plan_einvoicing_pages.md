Status: Implemented 2026-12-29 in the website repo (not yet pushed at time of writing).


# Website — ZRA Smart Invoice (Zambia) and DGI Facture Normalisée (DRC) pages

## Context
A visitor from Zambia or the DRC landing on litelinkerp.com can't tell that LiteLink handles the e-invoicing law in
their country. The home page mentions it in one bullet of the dark "Built for this market" section, and the
Zambia/DRC pages in one card each. The user wants dedicated, explanatory content: what ZRA Smart Invoice and the DGI
Facture Normalisée are, how they work, what to do and what not to do, and how LiteLink helps. It should be visible from
the home page. Source material: the user's brochure "ERP For DRC1.pdf" (EN + FR) plus public sources.

User-confirmed claims (2026-12-29), via the company's REST integration utility (built in Oracle APEX):
- Sales invoices and POS receipts are sent to ZRA (VSDC) / DGI (e-MCF) automatically on save, no re-typing.
- The fiscal number, signature/authentication code and verification QR code are printed on the invoice/receipt.
- Credit notes (returns/corrections) are fiscalised too (DRC: avoirs normalisés).
- Offline queue with automatic resend, plus a visible status: sent / pending / rejected.
- DGI wording follows the brochure: e-MCF (integrated with Sales/POS), e-UF (DGI fiscal units at counters/branches),
  e-DEF (portal sync). The user chose this over the public-source definition, where e-UF is the DGI's online tool for
  firms with no software.

Nothing else is claimed: no specific penalty amounts presented as fact, and no named certification unless the user
supplies it.

## Website repo
`C:\Manglu\SAKAL\New folder\Rigvedam-Website-main` (Vite + React, react-router, EN at `/x`, FR at `/fr/x`). Pages
are pre-rendered from `public/sitemap.xml` by `scripts/prerender.mjs`. Cloudflare Pages auto-deploys on push to
main (~1 min).

Reuse:
- `src/i18n` — `useLang`, `t(copy)`, `PageMeta`, `LLink`, `localePath`.
- `FR_EXCEPTIONS` in `src/i18n/paths.ts`, for French slugs.
- Page shell and visual style from `src/pages/Zambia.tsx` / `RdcFr.tsx`.
- `ScrollReveal`/`StaggerContainer` from `src/components/ScrollReveal.tsx`.
- Section pattern from `src/components/home/DRCHighlight.tsx`.

## Changes

### 1. Two new explainer pages, each in EN + FR
- `/e-invoicing/zambia-zra` (FR `/fr/facturation-electronique/zambie-zra`) — `src/pages/ZraSmartInvoice.tsx`
- `/e-invoicing/drc-dgi` (FR `/fr/facturation-electronique/rdc-dgi`) — `src/pages/DgiFactureNormalisee.tsx`.
  DRC visitors already get French first through the existing middleware.

Sections on each page:
1. **What it is.** Plain language.
   - ZRA: invoices are validated by ZRA through the VSDC at the moment of sale, and only validated invoices count.
   - DGI: every invoice is issued through a DGI-approved system, which adds its security elements (DEF number,
     authentication code, QR).
2. **Who must comply and key dates.**
   - ZRA: VAT-registered taxpayers; grace period mid-2024, penalties from Oct 2024; input VAT only on Smart Invoice
     transactions from 1 Jan 2025.
   - DGI: VAT-liable taxpayers from 1 Dec 2025; grace periods over in 2026; the buyer needs a facture normalisée to
     deduct VAT.
   - Each line is worded "per ZRA/DGI notices" with a link to the official site.
3. **How it works.** A 5-step flow diagram: sale in LiteLink → sent to VSDC / e-MCF → validated by ZRA / DGI → fiscal
   code + QR returned → printed on the invoice; offline → queued → resent.
4. **Do / Don't.** Two columns.
   - Do: issue every invoice from an approved system; capture the buyer's TPIN/NIF; use the right tax codes; issue
     credit notes through the system; keep the fiscal number and QR on every printed copy.
   - Don't: hand-written or Excel invoices; editing or deleting a validated invoice; re-typing invoices into a second
     system; issuing a "refund" without a credit note.
5. **What happens if you don't.** Stated qualitatively: fines, input-VAT claims refused (your customers' too), audit
   matching against VAT returns. Links to the official sources.
6. **How LiteLink handles it.** The four confirmed claims above, plus the DGI e-MCF / e-UF / e-DEF block from the
   brochure. Includes a sample invoice card showing the fiscal block (number, auth code, QR placeholder), styled like
   the brochure.
7. **FAQ.** 5-6 questions, also emitted as FAQPage JSON-LD for search.
8. **CTA.** Book a demo plus WhatsApp. A disclaimer line: "Rules change — always check ZRA/DGI official notices."

### 2. Make it visible from the home page and navigation
- **New home section** `src/components/home/EInvoicingCompliance.tsx`, placed right after `PainSolution` in
  `src/pages/Index.tsx`: "E-invoicing, handled" with two cards (ZRA Smart Invoice — Zambia; DGI Facture
  Normalisée — RDC), three bullets each, and a link to each page.
- **Hero** (`src/components/home/Hero.tsx`): add "ZRA Smart Invoice" and "DGI Facture Normalisée" chips to the
  "What's inside" row.
- **Navbar** (`src/components/Navbar.tsx`): a new item "E-Invoicing" / "Facturation électronique" with a two-link
  dropdown, mirroring the existing Solutions dropdown (desktop and mobile menu).
- **Cross-links**: the e-invoicing cards in `Zambia.tsx`, `DRC.tsx` and `RdcFr.tsx`, the two existing blog posts'
  CTAs (`src/data/posts.ts`), and the Footer.

### 3. Routing, SEO, tests
- `src/App.tsx`: add both routes to the shared route table.
- `src/i18n/paths.ts`: add the two French slug exceptions; extend `src/i18n/paths.test.ts`.
- `public/sitemap.xml`: add the 4 URLs. Pre-rendering and hreflang then work automatically.
- Page titles and descriptions use target terms: "ZRA Smart Invoice software Zambia", "logiciel facture normalisée
  DGI RDC", "e-MCF".

### 4. Project record
Save this plan as `sakal/docs/sales/plan_einvoicing_pages.md` in the app repo, with a Status line. Flag in the
handover that the brochure's e-UF wording differs from public sources (user chose the brochure wording).

## Verification
- `npm test`, `npm run build` (pre-render must produce the 4 new HTML files), `npm run preview`.
- `curl` each new URL plus `/` and `/fr`: the raw HTML must contain the page's own title and body text (not an empty
  root), plus hreflang links.
- Playwright screenshots at 390 px and 1280 px for both pages, EN and FR, and the home section. Check the navbar
  dropdown on desktop and the mobile menu.
- Show the user the local preview before pushing. Push only with OK; then re-fetch the live URLs and ask the user to
  request indexing for the 4 new URLs in Search Console.

## Sources (fact-check during build)
lookuptax.com/docs/einvoicing/smart-invoice-einvoicing-zambia, vatupdate.com (Zambia booklet 2026-08),
edicomgroup.com (Zambia + DRC), cleartax.com/zm, sovos.com DRC update, Thomson Reuters DRC regulatory updates;
official: zra.org.zm, dgi.gouv.cd.
