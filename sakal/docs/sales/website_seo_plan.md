Status: Phase 1 built and committed locally in the website repo (`13b9b63`, not pushed) — 2026-12-26.

# LiteLink ERP website — search visibility plan (Zambia & DRC)

Website source: `C:\Manglu\SAKAL\New folder\Rigvedam-Website-main` (github.com/LiteLinkErp/Rigvedam-Website,
Vite + React, hosted on Cloudflare Pages).

## 1. Where the site stood (2026-12-26)

- A Google search for "LiteLink ERP" or "litelinkerp.com" found nothing about the site.
- Every page reached search engines as the same empty shell (`<div id="root"></div>`). Titles, descriptions and
  text were only added in the browser by JavaScript, so most crawlers and every WhatsApp/LinkedIn link preview
  saw one generic page.
- No Zambia page, nothing in French, and no blog content. The pages that rank for these searches today are
  guides and comparison articles written by Odoo partners and local vendors (for example "best accounting
  software in Zambia 2026"), not product pages.

## 2. Done in phase 1 (commit `13b9b63` in the website repo)

| Change | Why it matters |
|---|---|
| Every page in the sitemap is pre-rendered to real HTML at build time (`scripts/prerender.mjs`, `src/entry-server.tsx`, run by `npm run build`) | Search engines and link previews now see each page's own title, description and text without running JavaScript |
| New `/zambia` page (English) | Targets "inventory / POS / accounting software Zambia", ZRA Smart Invoice, Kwacha + USD |
| New `/fr/rdc` page (French, `lang="fr"`, paired with `/drc` via hreflang) | First French content; targets "logiciel de gestion commerciale RDC", facture normalisée DGI, OHADA |
| Blog with two articles: a Zambia software checklist (EN) and "Facture normalisée en RDC" (FR) | Content that answers what buyers search for, like the pages that rank now |
| Sitemap updated (new pages, `lastmod`) | Tells Google what to index |
| Structured data: `areaServed` ZM + CD; Starter price fixed to $19 (it said $15, the Pricing page says $19) | Consistent facts in search results |
| Removed the `/* /index.html 200` catch-all from `public/_redirects` | Cloudflare Pages already falls back to `index.html`; the catch-all could hide the pre-rendered pages |

Checked locally: all 23 pages render with their own title, description and 230–990 words of text in the raw
HTML; the React app takes over with no console errors; links between the new pages work; the existing test
passes; no new type or lint errors.

## 3. What you need to do

1. **Push and deploy** the website repo (`git push` — Cloudflare Pages builds from GitHub). After deploy, open
   these in a browser and check each shows its own content: `/zambia`, `/fr/rdc`, `/blog`,
   `/blog/choosing-inventory-pos-software-zambia`, `/blog/facture-normalisee-rdc-ce-quil-faut-savoir`.
   `/blog` is the one to watch: Cloudflare's docs say it serves `blog.html`, but they don't mention the case where a
   `blog/` folder also exists.
2. **Google Search Console** (search.google.com/search-console): Add property → "Domain" → `litelinkerp.com` →
   add the TXT record it shows in Cloudflare DNS → Verify. Then Sitemaps → submit
   `https://www.litelinkerp.com/sitemap.xml`. Use "URL inspection" → "Request indexing" on `/`, `/zambia`,
   `/fr/rdc` and the two articles.
3. **Bing Webmaster Tools** (bing.com/webmasters): "Import from Google Search Console" — one click once step 2 is done.
4. **Google Business Profile** for Rigvedam Innovations (helps "software company near me" style searches and
   gives reviews a home).
5. **Branded app address**: add the custom domain `app.litelinkerp.com` to the `sakal-erp` Worker in the
   Cloudflare dashboard. Then I'll switch the Sign in / Register links from `sakal-erp.mtyagi84.workers.dev`
   (in `public/_redirects` and `src/lib/app-links.ts`) — a raw workers.dev address looks untrustworthy to buyers.
6. **Social profiles**: create LinkedIn and Facebook pages; I'll add them to the site's structured data
   (`sameAs`, currently empty) so Google links them to the site.

## 4. Next content and listings (phase 2)

Articles that match how buyers search (one every 2–3 weeks; French ones for DRC):
- "Logiciel de gestion de stock pour quincaillerie à Lubumbashi : ce qu'il faut vérifier"
- "POS software for pharmacies in Zambia: batch and expiry tracking"
- "USD et CDF dans la même comptabilité : comment éviter les erreurs de change"
- "Running several shops in Zambia: stock transfers and profit per branch"
- "Mobile money at the till: reconciling cash, card and MTN/Airtel payments"

Listings and links:
- Software directories: Capterra (Capterra South Africa already lists vendors serving Zambia), GetApp, G2,
  SourceForge, Software Advice — free vendor profiles.
- Local directories: ZambiaYP, GoAfrica (DRC), Google Business Profile.
- Partners: each implementation partner (see the Partners tab in `leads_zambia_drc.xlsx`) links to us from their site.

## 5. How to measure

- Search Console → Performance: impressions and clicks for "zambia", "rdc", "logiciel", "pos", "inventory".
- Pages indexed (Search Console → Pages) — target: all sitemap URLs within a few weeks of submitting.
- Contact-form and WhatsApp enquiries per month, asked "how did you find us?".
