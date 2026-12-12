-- ============================================================
-- Migration 240: outbound email sender address -- configurable, not
-- hardcoded.
-- ============================================================
-- Migration 238's fn_send_pending_outbound_emails hardcoded the sending
-- domain as notifications@litelinkerp.com -- a guess made before the
-- user had actually set up/verified a domain in Resend. The real
-- verified sending domain turned out to be rigvedam-innovations.com
-- (the company's own domain), with notifications@rigvedam-innovations.com
-- as the chosen address -- a third domain, distinct from both
-- litelinkerp.com (website) and litelinker.com (the notify-recipient
-- address already in ric_platform_settings).
--
-- Rather than hardcode this new literal too (same mistake, just moved),
-- it's added as a second ric_platform_settings row
-- ('outbound_sender_email') -- same "config table, not a literal" pattern
-- already used for notify_new_registration_email, so a future domain
-- change (e.g. once litelinkerp.com itself is verified) is a one-row SQL
-- update, not another migration.
-- ============================================================

INSERT INTO ric_platform_settings (setting_key, setting_value)
VALUES ('outbound_sender_email', 'notifications@rigvedam-innovations.com')
ON CONFLICT (setting_key) DO UPDATE SET setting_value = excluded.setting_value;

CREATE OR REPLACE FUNCTION fn_send_pending_outbound_emails(
    p_batch_size INTEGER DEFAULT 10
) RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_row        RECORD;
    v_api_key    TEXT;
    v_sender     TEXT;
    v_request_id BIGINT;
BEGIN
    SELECT decrypted_secret INTO v_api_key
    FROM vault.decrypted_secrets WHERE name = 'resend_api_key';

    v_sender := fn_get_platform_setting('outbound_sender_email');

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

        IF v_sender IS NULL THEN
            UPDATE ric_outbound_emails
                SET status = 'FAILED', error_message = 'OUTBOUND_SENDER_EMAIL_NOT_CONFIGURED'
                WHERE id = v_row.id;
            CONTINUE;
        END IF;

        BEGIN
            SELECT net.http_post(
                url     := 'https://api.resend.com/emails',
                headers := jsonb_build_object(
                    'Authorization', 'Bearer ' || v_api_key,
                    'Content-Type', 'application/json'
                ),
                body    := jsonb_strip_nulls(jsonb_build_object(
                    'from',    v_row.from_name || ' <' || v_sender || '>',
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
