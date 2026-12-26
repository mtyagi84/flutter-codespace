Status: Implemented 2026-12-26 — website phase 1 committed in the website repo (13b9b63, not pushed); sales docs + lead sheet in sakal/docs/sales/.
(that work is done and saved as sakal/docs/screens/plan_multi_shop_virtual_company.md).

# LiteLink ERP — Finding prospects in Zambia & DRC, UAE readiness, and search visibility

## Context
The product is feature-ready for Zambia/DRC retail and wholesale (offline-first, USD/CDF/ZMW multi-currency,
OHADA + Zambia charts, multi-shop). The user wants to (1) find target companies in DRC and Zambia, (2) know whether
the product is ready for the UAE (where they are now), and (3) know how the website shows up when someone searches
for software in DRC/Zambia. Decisions taken: **Zambia + DRC first** (UAE = written gap list only), **free lead
sources first**. The earlier strategy doc `sakal/docs/gtm_strategy_zambia_drc.md` (pricing, partner-first
distribution, WhatsApp, e-invoicing as fast-follow) stays the base; this plan makes it executable.

## Research findings (2026-12-26)

**Website search visibility — effectively invisible today.**
- A web search for "litelinkerp.com" / "LiteLink ERP" returns nothing about it (results are Blue Link ERP, eLiteERP).
- The homepage returns ~one line of readable text ("LiteLink ERP — Offline-First ERP & POS for Zambia & DRC"),
  which suggests a JavaScript-rendered page with little crawlable content. robots.txt and a 19-URL sitemap exist
  (/features, /pricing, /drc, /solutions/retail, /solutions/wholesale, /partners, /blog ...), but there is **no
  Zambia page, no French content found, and no mention of ZRA, DGI, OHADA or mobile money**.
- Who ranks instead: Zambia — Odoo partners (e.g. MJ Consultants' "best accounting software Zambia 2026" guides),
  Ecuenta, Ebizframe, Palladium, LS Central, Zoho. DRC (French queries) — Odoo partners in Gombe (BCC Services),
  ADA Management/Logico, Kagoo ERP, local start-ups covered by ACP. Content pages ("best software in Zambia",
  "logiciel de gestion commerciale RDC") are what win these searches, not product pages.
- The website source is NOT in this repo (this repo deploys the app to Cloudflare as `sakal-erp`); fixes need
  access to the site's own project.

**Free sources of prospect companies.**
- Zambia: PACRA free name search (search.pacra.org.zm) to verify a company; Google Maps listings by category and
  town (Lusaka, Kitwe, Ndola, Livingstone); D&B public directory pages list ~17,700 Zambian wholesale firms by
  sub-sector and town (names and towns visible free); ZACCI and trade fairs (Zambia International Trade Fair, Ndola).
- DRC: no public online RCCM/FEC member search; use Google Maps (Kinshasa Gombe/Limete, Lubumbashi, Kolwezi, Goma),
  mediacongo.net business listings, FEC events (631 new members in Oct 2026 alone), Lubumbashi chamber/mining
  suppliers. Lubumbashi has almost no ERP vendor presence online — a gap worth targeting.
- Both: LinkedIn (owners/finance managers of distributors), Odoo/Sage partner lists (as partner prospects, not
  customers), FMCG brand distributor networks, mining-supply wholesalers (Copperbelt / Haut-Katanga).

**UAE readiness — not ready for VAT-registered companies yet; possible for small shops after a short product pass.**
- Present: UAE is a registration country (+971), multi-currency, POS, multi-shop.
- Missing: no UAE chart of accounts / VAT 5% starter kit (kits are INDIAN, OHADA, ZAMBIA only); no FTA-format tax
  invoice (TRN on invoice, "Tax Invoice" wording); no Arabic UI (the app has no translation layer at all — this also
  means **no French UI for DRC**, a real gap for the DRC market); no e-invoicing.
- UAE e-invoicing (Peppol, via an FTA/MoF Accredited Service Provider): voluntary from 1 Jul 2026; businesses with
  AED 50M+ revenue mandatory from 1 Jan 2027; everyone else must appoint an ASP by 31 Mar 2027 and go live
  1 Jul 2027. Penalty reported: AED 5,000/month for not appointing an ASP. So a UAE offer needs an ASP integration
  path before mid-2027.
- The market is crowded (Zoho, Tally, Odoo, Focus, many local resellers); the product's offline-first strength
  matters less there. Verdict: keep UAE as phase 2, start with a gap list and the ASP question.

## Plan — what I will do

### 1. Prospect list workflow (free sources) — deliverable: a reusable lead sheet + first 100 leads per country
- Define the ideal customer profile per country: 1-5 location retail chains, wholesalers/distributors
  (FMCG, hardware, building materials, pharmacy/agro inputs, mining supplies), USD+local currency trading.
- Build a lead spreadsheet (xlsx in `sakal/docs/sales/`): company, country, city, sector, est. size, phone/WhatsApp,
  website, source, verified (PACRA yes/no), status, notes, language (EN/FR).
- Fill the first batch by research: Google Maps-style category/town searches and public directory pages
  (Zambia: Lusaka, Copperbelt; DRC: Kinshasa, Lubumbashi), plus a separate tab of 10-20 implementation-partner
  candidates (accounting firms / IT resellers already selling Odoo/Sage locally).
- Note: I can research and compile from public web pages; I cannot scrape at scale or log into LinkedIn — the user
  (or a VA) extends the list using the same sheet and the search recipes written into it.

### 2. Website search-visibility audit + fix list — deliverable: `sakal/docs/sales/website_seo_plan.md`
- Full page-by-page check of the live site (each sitemap URL): crawlable text, titles/descriptions, headings,
  language, local keywords, contact/WhatsApp/demo paths.
- Target search terms: Zambia (EN) — "inventory software Zambia", "POS system Lusaka", "ZRA smart invoice software",
  "accounting software Zambia"; DRC (FR) — "logiciel de gestion de stock RDC", "logiciel de facturation Kinshasa",
  "logiciel comptable OHADA", "caisse enregistreuse Lubumbashi".
- Fix list in priority order: make pages render real text for crawlers (pre-render/static pages if the site is a
  JS app); add a /zambia page and a French DRC section (/fr); local keywords (offline, USD/CDF/ZMW, OHADA, ZRA, DGI,
  mobile money); Google Search Console + Bing Webmaster submission; Google Business Profile; 4-6 content articles
  modeled on what currently ranks ("Best inventory software for Zambian wholesalers 2027", "Facture normalisée
  DGI : ce qu'il faut savoir"); listings on Capterra/GetApp/G2/SourceForge (Capterra South Africa lists Zambian
  vendors) and partner/directory backlinks.
- **Website source located**: `C:\Manglu\SAKAL\New folder\Rigvedam-Website-main` (repo
  github.com/LiteLinkErp/Rigvedam-Website, Vite + React + react-helmet-async, Cloudflare Pages with
  `functions/api/contact.ts`). Confirmed cause of the invisibility: `index.html` ships an empty `<div id="root">`;
  per-page titles/descriptions are only set in the browser by Helmet, and `public/_redirects` sends every path to
  `/index.html`. Google may eventually render it; Bing, WhatsApp/LinkedIn link previews and most other crawlers
  see one generic page.
- **Fixes to apply in that repo** (one commit each, built and checked locally, pushed only with the user's OK):
  1. Build-time pre-rendering: a `scripts/prerender.mjs` run after `vite build` that serves `dist/`, opens every
     sitemap route with Playwright (already a devDependency) and writes the rendered HTML to
     `dist/<route>/index.html`, so each page is served as real text with its own title/description. Wire it into
     `npm run build`.
  2. New `/zambia` page (Lusaka/Copperbelt, ZMW + USD, ZRA Smart Invoice compliance via the REST integration
     utility, mobile money) and a French DRC page (DGI e-invoicing compliance, OHADA, USD + CDF)
     (`/fr/rdc`, the current `src/pages/DRC.tsx` is English only), with `hreflang` links between EN/FR.
  3. `public/sitemap.xml`: add new pages and `lastmod`; keep robots.txt pointing to it.
  4. Organization JSON-LD in `index.html`: fill `sameAs` (LinkedIn, Facebook, WhatsApp), add
     `areaServed` (ZM, CD).
  5. Move Sign-in/Register from the raw `sakal-erp.mtyagi84.workers.dev` URL in `public/_redirects` to a branded
     `app.litelinkerp.com` (Cloudflare custom domain on the `sakal-erp` Worker — a dashboard step for the user).
  6. First 2 articles in `src/pages/Blog.tsx` structure (EN Zambia + FR DRC), the rest listed in the SEO plan.
- After deploy: the user adds the site to Google Search Console and Bing Webmaster Tools and submits the sitemap
  (needs their Google account); I write the step-by-step.

### 3. Outreach kit — deliverable: `sakal/docs/sales/outreach_kit.md`
- WhatsApp and email first-contact messages in English (Zambia) and French (DRC), a partner-recruitment pitch,
  a 15-minute demo script built on the product's real strengths (works offline, USD + local currency, multi-shop
  with per-shop P&L, cash transfer to head office, barcode POS), and objection answers (e-invoicing status, price,
  data safety).
- Compliance positioning: ZRA Smart Invoice (Zambia) and DGI e-invoicing (DRC) are covered by the company's
  existing pluggable REST-enabled integration utility (built in Oracle APEX) — presented as available, a lead
  selling point in the kit, the website's Zambia/DRC pages and the SEO keywords ("ZRA smart invoice software",
  "facture normalisée DGI"). The demo script shows it as a connected service.

### 4. UAE readiness gap list — deliverable: section in `sakal/docs/sales/uae_readiness.md`
- Product gaps with rough size: UAE VAT 5% starter kit + chart of accounts (small, same pattern as the Zambia kit,
  migrations 180-183); FTA tax-invoice print template with TRN (small); Arabic + RTL UI (large — app has no
  localization layer; the same layer would give French for DRC); Peppol e-invoicing via an ASP (medium, partner
  dependent, needed by Jul 2027).
- Recommendation: build the translation layer once (French first for DRC, Arabic later), and only then decide on
  UAE.

## Files
- New: `sakal/docs/sales/leads_zambia_drc.xlsx`, `sakal/docs/sales/website_seo_plan.md`,
  `sakal/docs/sales/outreach_kit.md`, `sakal/docs/sales/uae_readiness.md`.
- Reference/extend: `sakal/docs/gtm_strategy_zambia_drc.md` (user's draft — leave as is, link to the new files).
- Website repo (`New folder/Rigvedam-Website-main`): new `scripts/prerender.mjs`, `src/pages/Zambia.tsx`,
  French DRC page, route entries in `src/App.tsx`, `public/sitemap.xml`, `index.html` JSON-LD, `public/_redirects`,
  `package.json` build script.
- No LiteLink app code changes in this plan. Localization (French/Arabic) and e-invoicing are product work for
  later plans.

## Verification
- Lead sheet: every row has a source link and a verified/unverified flag; spot-check 10 rows (phone/Maps listing
  exists; Zambian rows checked on PACRA name search).
- Website: `npm run build` then `npm run preview`; `curl` each sitemap route and confirm the raw HTML contains
  that page's own `<title>`, description and body text (not an empty root); existing `npm test` and Playwright
  tests still pass; after deploy, re-fetch the live pages the same way, then confirm indexing in Search Console.
- Outreach kit: French texts reviewed by a native speaker before use.

## Sources consulted
UAE e-invoicing: abmagazine.accaglobal.com (Feb 2026), zoho.com/ae, sovos.com, tradeshift.com, mondaq.com,
middleeastbriefing.com. Zambia/DRC market: mjconsultants-co-zm.pages.dev guides, capterra.co.za, lsretail.com,
odoo.com partner pages (BCC Services, EIMS), acp.cd, ohada.com, mediacongo.net. Lead sources: pacra.org.zm,
businessdataguide.com, dnb.com business directory, globaldatabase.com, acp.cd (FEC). Website: litelinkerp.com,
/robots.txt, /sitemap.xml.
