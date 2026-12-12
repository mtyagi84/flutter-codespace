Status: Approved 2026-12-11, implemented and deployed 2026-12-12 — fully live and verified end-to-end (real Resend send confirmed) 2026-12-12.

# Email Onboarding Notifications + SAKAL→LiteLink Visible Rebrand

## Context
Two things needed to happen before starting distribution/marketing:

1. **Onboarding email flow.** `fn_register_client` created a new tenant (client+company+location+admin user)
   but sent **no email at all** — not to the new client ("welcome"), not to the platform owner ("someone just
   registered").
2. **Visible rebrand.** "SAKAL ERP" was found to already be taken as a name, so the product is renamed to
   **LiteLink ERP** (the user's own existing name — website www.litelinkerp.com, email info@litelinker.com).
   Explicit instruction: do not touch code — no class renames, no file renames, no package/bundle IDs, no DB
   table prefixes. Only text a user actually *sees* changes.

Investigation found the rename was already partly done from an earlier session — `AppConfig.appName` was
already `'LiteLink ERP'` and consumed by `MaterialApp.title`/`landing_screen.dart`. What was missing: every
remaining hardcoded `'SAKAL'` literal, plus native-shell metadata (Android/iOS/Windows) and the web manifest.

## Part A — Email on registration

### Scope decision
Full messaging infrastructure (WhatsApp, payment reminders, per-tenant SMTP override, PDF attachments) stays
scoped separately in `plan_email_whatsapp_integration.md` (approved 2026-08-28, not started) — this plan builds
only the two transactional emails needed now, but reuses that doc's foundation (queue table + `pg_cron`/`pg_net`
worker + Resend) so that plan's later phases can extend this without rework.

### Decisions made with the user
- **Email provider: Resend, free tier** (3,000 emails/month — comfortably above onboarding volume). Considered
  and explicitly rejected self-hosting SMTP — no cost benefit at this volume, and real deliverability/ops risk
  (fresh IP has no sending reputation, warm-up takes weeks, blacklist monitoring is ongoing work) for a
  problem Resend already solves for free.
- **Internal notification recipient: a config table** (`ric_platform_settings`), not hardcoded — so the
  address can change without a new migration.
- **Welcome email: fuller onboarding-style content** — a short getting-started checklist, not just a bare
  confirmation.

### What was built (migration 238 + `fn_register_client.sql`)
- `ric_platform_settings` — platform-level (not per-tenant) key/value config, seeded with
  `notify_new_registration_email = info@litelinker.com`. No client/tenant role can read it (service_role only)
  — no Settings screen in v1, edited via direct SQL.
- `fn_get_platform_setting(key)` — reads a value from the table above.
- `ric_outbound_emails` — the send queue (id, client_id, company_id, to_email/to_name, from_name, reply_to,
  subject, html_body, template_key, status PENDING/SENDING/SENT/FAILED, net_request_id, error_message,
  created_at, sent_at). Field-compatible with the bigger plan's eventual `ric_outbound_messages` so it can be
  widened later, not replaced.
- `fn_enqueue_email(...)` — inserts a row. Called twice from `fn_register_client`, in the SAME transaction as
  every other insert — a client can't exist without both emails being queued.
- `fn_send_pending_outbound_emails()` — pg_cron tick #1: claims PENDING rows (`FOR UPDATE SKIP LOCKED`, same
  proven shape as migration 156's `ric_report_jobs` worker), calls Resend's REST API via `pg_net`
  (`net.http_post`, returns a request_id immediately — pg_net is async), stores `net_request_id`, sets status
  `SENDING`. If the Resend API key isn't in Supabase Vault yet, marks the row `FAILED` with a clear
  `RESEND_API_KEY_NOT_CONFIGURED` rather than hanging or silently doing nothing.
- `fn_poll_outbound_email_results()` — pg_cron tick #2: reads `net._http_response` for `SENDING` rows'
  `net_request_id`s once the async HTTP response has landed, resolves to `SENT`/`FAILED`.
- `v_outbound_email_log` — thin view for direct-SQL status checking (no Flutter screen in v1; a Message Log
  report is deferred to the fuller messaging platform).
- `fn_register_client.sql` — queues the welcome email (to `p_admin_email`, fuller onboarding checklist) and
  the internal notification (to whatever `fn_get_platform_setting('notify_new_registration_email')` returns)
  right before its final `return`.

### Approved email copy
**Welcome → new admin** — Subject: "Welcome to LiteLink ERP, {business_name}!" Body: greeting, Client ID,
trial end date, a 5-item getting-started checklist (Accounting Setup, invite users, Till/POS setup, Master
Data, Reports), contact info, sign-off.

**Internal notification → platform owner** — Subject: "New registration: {business_name} ({client_no})."
Body: business name, client no, contact name/email/phone, country, plan (TRIAL + end date), registered
timestamp.

### Deployed 2026-12-12
Migration 238, migration 239 (follow-up, see below), and `fn_register_client.sql` are all live on the dev
Supabase project. `pg_net` was enabled as part of this deploy (it wasn't on yet). Verified end-to-end with two
real throwaway registrations via direct SQL: both the welcome and internal-notification rows are correctly
queued (right recipients, right subjects, right template keys); manually running
`fn_send_pending_outbound_emails()` with no Resend key yet in Vault correctly marks both `FAILED` with
`RESEND_API_KEY_NOT_CONFIGURED` — the intended "visible failure, not a silent no-op" behavior — rather than
hanging or erroring the registration itself. Both throwaway tenants were purged afterward via
`fn_delete_client_permanently`.

**Real gap found and fixed while verifying**: `fn_delete_client_permanently` (migration 229) predated
`ric_outbound_emails` and purges under `SET LOCAL session_replication_role = replica` (FK checks intentionally
disabled for that transaction) — a table not in its explicit list gets silently orphaned instead of raising an
error. The first throwaway tenant's two email rows were left behind pointing at a deleted `client_id`. Fixed in
migration 239 (`CREATE OR REPLACE`, full function body reproduced, `ric_outbound_emails` added to the table
list) and confirmed via a second register-then-purge cycle leaving zero orphaned rows.

### Sender domain correction (migration 240)
The real verified Resend sending domain turned out to be **rigvedam-innovations.com** (the company's own
domain) — a third domain, distinct from litelinkerp.com (website) and litelinker.com (notify-recipient
address). Migration 238's hardcoded `notifications@litelinkerp.com` literal was replaced with a second
`ric_platform_settings` row (`outbound_sender_email = notifications@rigvedam-innovations.com`), same
config-table pattern as the notify-recipient address — a future domain change is a one-row SQL update, not
another migration.

### Live end-to-end verification, 2026-12-12 — real Resend send confirmed
With the Resend API key stored in Supabase Vault (`resend_api_key`), a real throwaway registration was run and
both queued emails sent through the worker:
- **Welcome email** (to a fake `@example.com` test address) — Resend correctly rejected it with HTTP 422
  "Invalid `to` field... example.com", an expected failure of the test fixture, not a bug — a real admin email
  address would send fine.
- **Internal notification** (to the real `info@litelinker.com`) — Resend returned HTTP 200 with a real email
  ID (`01a26989-ae40-7efa-ad99-083c288ef56b`), and `fn_poll_outbound_email_results()` correctly resolved the
  row to `SENT`. User asked to confirm actual inbox delivery.

Throwaway test tenant purged afterward via `fn_delete_client_permanently` — zero rows left behind.

**Fully live.** No further setup needed — the pipeline (queue → `pg_net` send → async poll → `SENT`/`FAILED`)
works end-to-end against the real Resend API.

## Part B — Visible rebrand: SAKAL → LiteLink, made dynamic going forward

**Rule applied everywhere: only the string a user reads changed. No file renamed, no class renamed, no
identifier (package name, DB prefix, Dart class like `SakalApp`/`SakalAutocomplete`) touched.**

### 1. Centralized every in-app string behind `AppConfig`
`lib/core/config/app_config.dart` gained `shortName = 'LiteLink'` alongside the existing `appName = 'LiteLink
ERP'`. Every remaining hardcoded `'SAKAL'`/`'Sakal'` literal was converted to interpolate one of these two
constants instead — `login_screen.dart` (×3), `pos_device_setup_screen.dart` (×2), `pos_new_sale_screen.dart`,
`pos_pin_login_screen.dart` (also recolored its "S" logo-mark badge to "L"), `pos_price_check_screen.dart`,
`coa_import_screen.dart` (×5, including one the original plan missed, found by re-reading the file). `app.dart`'s
stale comment (claiming `AppConfig.appName` was "still SAKAL") was corrected and `MaterialApp.title` now reads
`AppConfig.appName` directly instead of a separate literal. **A future rename is now a two-constant edit in
one file** for everything Flutter renders.

### 2. Native/web shell — documented as a fixed checklist (can't be made dynamic)
Fixed directly (these are read by each platform's own build tooling, not by Dart at runtime, so can't point at
`AppConfig`): `android/app/src/main/AndroidManifest.xml` (`android:label`), `ios/Runner/Info.plist`
(`CFBundleName` + `CFBundleDisplayName`), `windows/runner/Runner.rc` (`FileDescription`/`InternalName`/
`ProductName`), `windows/runner/main.cpp` (the `window.Create(L"...", ...)` title-bar string), `web/index.html`
(meta description + loading-splash `<span>`), `web/manifest.json` (`name`/`short_name`). A **"Rebranding"**
section was added to `CLAUDE.md` listing exactly these 6 files plus the 2 `AppConfig` constants, so a future
rename needs no re-investigation.

### Explicitly not touched
`pubspec.yaml` name/description, `com.rigevedam.sakal` package/bundle IDs, the local Drift DB file name
(`'sakal_local'`/`AppConfig.localDbName`), every `Sakal*` Dart class name, every `sakal/docs/...` path in code
comments, `AppConfig.companyName` (the legal company name, separate from the product name) — all internal
identifiers or out of scope per the user's explicit instruction.

## Verification performed
- `flutter analyze` on all 8 changed Dart files: clean, 0 issues (after fixing two `prefer_const_constructors`/
  `unnecessary_const` lints that came up mid-edit).
- Full grep sweep of `lib/`, `web/`, `android/`, `ios/`, `windows/` for `SAKAL`/`Sakal`/`sakal` post-edit —
  every remaining hit manually triaged: all are internal identifiers (package IDs, `Sakal*` class names,
  `sakal.exe` build artifact, CMake project/binary names) or code comments, correctly out of scope.
- Backend (migration 238 + `fn_register_client.sql`): written and internally reviewed (positional `format()`
  args, `pg_net`'s scalar-not-composite return type, `jsonb_strip_nulls` for the optional `reply_to` field) —
  **not yet run against Supabase**, pending the Resend account/API key/Vault setup above.
