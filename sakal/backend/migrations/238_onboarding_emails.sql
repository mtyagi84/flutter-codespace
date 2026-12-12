-- ============================================================
-- Migration 238: Onboarding emails (welcome + internal "new
-- registration" notification), sent from fn_register_client via a
-- generic outbound-email queue + pg_cron/pg_net worker calling Resend.
-- ============================================================
-- Scope: deliberately narrow -- just the two transactional emails fired
-- at registration. The fuller messaging platform (WhatsApp, payment
-- reminders, per-tenant SMTP override, PDF attachments) stays scoped in
-- sakal/docs/screens/plan_email_whatsapp_integration.md (approved
-- 2026-08-28, not started) -- this migration's ric_outbound_emails is
-- narrower than that plan's own ric_outbound_messages (no channel/
-- retry_count/related_doc columns) but field-compatible, so Phase 2+ of
-- the bigger plan can widen it later rather than replace it.
--
-- Provider: Resend (user-confirmed, free tier -- 3,000 emails/month,
-- comfortably above onboarding volume). The API key is NOT stored in any
-- table here -- it's a real secret, so it lives in Supabase Vault
-- (Project Settings -> Vault, or `select vault.create_secret('<key>',
-- 'resend_api_key')`), read via vault.decrypted_secrets at send time.
-- This migration is inert (queues rows, never actually calls Resend)
-- until that secret exists -- fn_send_pending_outbound_emails() raises a
-- clear RESEND_API_KEY_NOT_CONFIGURED and marks the row FAILED rather
-- than silently doing nothing, so this is visible immediately in
-- v_outbound_email_log instead of a mystery "no email arrived".
--
-- Async pg_net pattern: net.http_post() returns immediately with a
-- request_id; the actual HTTP response lands later in net._http_response.
-- Two cron ticks, not one: fn_send_pending_outbound_emails() fires the
-- request and records request_id (status -> SENDING); a second tick,
-- fn_poll_outbound_email_results(), reads net._http_response for those
-- request_ids and resolves SENDING -> SENT/FAILED. Mirrors migration
-- 156's own proven pg_cron queue shape (ric_report_jobs/
-- fn_process_pending_report_jobs) -- SKIP LOCKED, one row's failure never
-- blocks the batch.
-- ============================================================


-- ============================================================
-- PIECE A -- ric_platform_settings: platform-level (NOT per-tenant) key/
-- value config, so "who gets notified when someone registers" is a data
-- change, not a migration. No RLS write path from the client at all in
-- v1 (no Settings screen yet) -- edited via direct SQL only; still
-- modeled as a real table (not a hardcoded literal) so a future admin
-- screen can read/write it with zero schema change.
-- ============================================================
CREATE TABLE IF NOT EXISTS ric_platform_settings (
    setting_key   TEXT PRIMARY KEY,
    setting_value TEXT NOT NULL,
    updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE ric_platform_settings ENABLE ROW LEVEL SECURITY;
-- Platform-internal, not tenant data -- no tenant/client should ever see
-- this, regardless of role. Only the service_role (used by pg_cron
-- workers and direct SQL-editor sessions) can touch it.
REVOKE ALL ON ric_platform_settings FROM anon, authenticated;
GRANT ALL ON ric_platform_settings TO service_role;

-- Corrected 2026-12-12 (was 'info@litelinker.com', the wrong domain --
-- the real address is on litelinkerp.com, matching the website domain).
-- This migration already ran on the dev DB before the correction, so the
-- fix was applied live via a one-row UPDATE, not a new migration -- this
-- edit only matters for a FUTURE fresh environment deploy, per this
-- project's own "editing a run migration does nothing" rule.
INSERT INTO ric_platform_settings (setting_key, setting_value)
VALUES ('notify_new_registration_email', 'info@litelinkerp.com')
ON CONFLICT (setting_key) DO NOTHING;

CREATE OR REPLACE FUNCTION fn_get_platform_setting(p_key TEXT)
RETURNS TEXT LANGUAGE sql STABLE AS $$
    SELECT setting_value FROM ric_platform_settings WHERE setting_key = p_key;
$$;


-- ============================================================
-- PIECE B -- ric_outbound_emails: the queue. No client_id/company_id FK
-- constraint (NULL allowed) -- the internal "new registration" email has
-- no sensible company_id yet at the instant it's queued inside
-- fn_register_client (the INSERT happens in the same statement that
-- creates ric_companies, but conceptually this email is about the
-- platform, not scoped to one tenant's own data).
-- ============================================================
CREATE TABLE IF NOT EXISTS ric_outbound_emails (
    id              UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    client_id       UUID        REFERENCES ric_clients(id),
    company_id      UUID        REFERENCES ric_companies(id),
    to_email        TEXT        NOT NULL,
    to_name         TEXT,
    from_name       TEXT        NOT NULL DEFAULT 'LiteLink ERP',
    reply_to        TEXT,
    subject         TEXT        NOT NULL,
    html_body       TEXT        NOT NULL,
    template_key    TEXT        NOT NULL,   -- 'WELCOME'/'NEW_REGISTRATION_NOTIFY' today; no CHECK --
                                             -- a future caller adds its own key with zero migration here
    status          TEXT        NOT NULL DEFAULT 'PENDING'
                    CHECK (status IN ('PENDING','SENDING','SENT','FAILED')),
    net_request_id  BIGINT,                 -- pg_net's request_id while SENDING; resolved by the poller
    error_message   TEXT,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    sent_at         TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_outbound_emails_pending
    ON ric_outbound_emails(status, created_at) WHERE status = 'PENDING';
CREATE INDEX IF NOT EXISTS idx_outbound_emails_sending
    ON ric_outbound_emails(net_request_id) WHERE status = 'SENDING';

ALTER TABLE ric_outbound_emails ENABLE ROW LEVEL SECURITY;
-- Entirely server-side (queued from inside SECURITY DEFINER functions,
-- processed by the pg_cron worker) -- no client ever reads/writes this
-- table directly, so there's no tenant-scoped auth_rw_ policy to write.
REVOKE ALL ON ric_outbound_emails FROM anon, authenticated;
GRANT ALL ON ric_outbound_emails TO service_role;


CREATE OR REPLACE FUNCTION fn_enqueue_email(
    p_client_id    UUID,
    p_company_id   UUID,
    p_to_email     TEXT,
    p_to_name      TEXT,
    p_subject      TEXT,
    p_html_body    TEXT,
    p_template_key TEXT,
    p_reply_to     TEXT DEFAULT NULL
) RETURNS UUID LANGUAGE plpgsql AS $$
DECLARE
    v_id UUID;
BEGIN
    INSERT INTO ric_outbound_emails
        (client_id, company_id, to_email, to_name, reply_to, subject, html_body, template_key)
    VALUES
        (p_client_id, p_company_id, lower(trim(p_to_email)), p_to_name, p_reply_to, p_subject, p_html_body, p_template_key)
    RETURNING id INTO v_id;

    RETURN v_id;
END;
$$;


-- ============================================================
-- PIECE C -- the pg_cron / pg_net worker, two ticks.
-- ============================================================
CREATE EXTENSION IF NOT EXISTS pg_net;
-- NOTE: on Supabase, enable "pg_net" under Database -> Extensions in the
-- dashboard first if the SQL Editor role lacks CREATE EXTENSION
-- privilege -- if this line errors, enable it there and re-run; every
-- statement below is safe to re-run.

CREATE OR REPLACE FUNCTION fn_send_pending_outbound_emails(
    p_batch_size INTEGER DEFAULT 10
) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_row        RECORD;
    v_api_key    TEXT;
    v_request_id BIGINT;
BEGIN
    SELECT decrypted_secret INTO v_api_key
    FROM vault.decrypted_secrets WHERE name = 'resend_api_key';

    FOR v_row IN
        SELECT * FROM ric_outbound_emails
        WHERE status = 'PENDING'
        ORDER BY created_at
        LIMIT p_batch_size
        FOR UPDATE SKIP LOCKED
    LOOP
        IF v_api_key IS NULL THEN
            UPDATE ric_outbound_emails
                SET status = 'FAILED', error_message = 'RESEND_API_KEY_NOT_CONFIGURED'
                WHERE id = v_row.id;
            CONTINUE;
        END IF;

        BEGIN
            -- net.http_post returns the request_id directly as a scalar
            -- bigint (confirmed against Supabase's own pg_net docs) --
            -- NOT a composite row, so no (...).id projection here.
            SELECT net.http_post(
                url     := 'https://api.resend.com/emails',
                headers := jsonb_build_object(
                    'Authorization', 'Bearer ' || v_api_key,
                    'Content-Type', 'application/json'
                ),
                -- jsonb_strip_nulls: reply_to is optional -- Resend
                -- rejects/ignores a null differently across endpoints,
                -- so omit the key entirely rather than send it as null.
                body    := jsonb_strip_nulls(jsonb_build_object(
                    'from',    v_row.from_name || ' <notifications@litelinkerp.com>',
                    'to',      jsonb_build_array(v_row.to_email),
                    'reply_to', v_row.reply_to,
                    'subject', v_row.subject,
                    'html',    v_row.html_body
                ))
            ) INTO v_request_id;

            UPDATE ric_outbound_emails
                SET status = 'SENDING', net_request_id = v_request_id
                WHERE id = v_row.id;

        EXCEPTION WHEN OTHERS THEN
            UPDATE ric_outbound_emails
                SET status = 'FAILED', error_message = SQLERRM
                WHERE id = v_row.id;
        END;
    END LOOP;
END;
$$;

-- Second tick -- resolves SENDING rows once pg_net's own async response
-- lands in net._http_response. A row stuck SENDING for a long time
-- (response never arrived) is left alone rather than guessed at --
-- visible in v_outbound_email_log as a stale SENDING row, not silently
-- reclassified either way.
CREATE OR REPLACE FUNCTION fn_poll_outbound_email_results()
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_row RECORD;
    v_resp RECORD;
BEGIN
    FOR v_row IN
        SELECT * FROM ric_outbound_emails WHERE status = 'SENDING' AND net_request_id IS NOT NULL
        FOR UPDATE SKIP LOCKED
    LOOP
        SELECT status_code, content INTO v_resp
        FROM net._http_response WHERE id = v_row.net_request_id;

        CONTINUE WHEN v_resp IS NULL; -- response not landed yet, check again next tick

        IF v_resp.status_code BETWEEN 200 AND 299 THEN
            UPDATE ric_outbound_emails SET status = 'SENT', sent_at = now() WHERE id = v_row.id;
        ELSE
            UPDATE ric_outbound_emails
                SET status = 'FAILED',
                    error_message = format('Resend returned HTTP %s: %s', v_resp.status_code, v_resp.content)
                WHERE id = v_row.id;
        END IF;
    END LOOP;
END;
$$;

SELECT cron.unschedule('send-pending-outbound-emails') WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'send-pending-outbound-emails');
SELECT cron.schedule('send-pending-outbound-emails', '* * * * *', $$SELECT fn_send_pending_outbound_emails();$$);

SELECT cron.unschedule('poll-outbound-email-results') WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'poll-outbound-email-results');
SELECT cron.schedule('poll-outbound-email-results', '* * * * *', $$SELECT fn_poll_outbound_email_results();$$);


-- ============================================================
-- PIECE D -- a thin log view for direct SQL inspection (no Flutter screen
-- in v1 -- the plan's own Phase 1 Message Log report is deferred until
-- the fuller messaging platform is built; this view exists so the status
-- of these two emails is checkable without reading the raw table).
-- ============================================================
CREATE OR REPLACE VIEW v_outbound_email_log AS
SELECT id, client_id, company_id, to_email, subject, template_key, status, error_message, created_at, sent_at
FROM ric_outbound_emails
ORDER BY created_at DESC;

ALTER VIEW v_outbound_email_log SET (security_invoker = true);
REVOKE ALL ON v_outbound_email_log FROM anon, authenticated;
GRANT ALL ON v_outbound_email_log TO service_role;
