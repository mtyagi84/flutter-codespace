-- ============================================================
-- fn_register_client
-- Creates client + company + location + first admin in one
-- transaction. Called from Flutter on first-time registration.
-- PostgREST: POST /rest/v1/rpc/fn_register_client
--
-- 2026-10-15: added p_admin_email -- the admin user's own sign-in email,
-- genuinely distinct from p_email (the business/registration contact
-- email, written only to ric_clients.registration_email from here on).
-- Previously this function reused p_email for BOTH purposes. Inserted
-- mid-signature (not appended), so the OLD 15-arg overload is dropped
-- explicitly below rather than left as a dead orphan -- see this
-- project's own documented "appending a parameter creates a silent
-- overload" gotcha.
--
-- 2026-12-11: queues two onboarding emails via fn_enqueue_email
-- (migration 238) -- a welcome email to the new admin, and an internal
-- "new registration" notification to whoever
-- fn_get_platform_setting('notify_new_registration_email') currently
-- holds. Both are enqueued in this SAME transaction as every insert
-- above -- if the transaction rolls back, no half-registered client
-- ever gets a welcome email, and no email row survives without its
-- client. Actually sending happens asynchronously via the pg_cron/
-- pg_net worker those tables define -- this function never blocks on
-- an HTTP call.
-- ============================================================

drop function if exists fn_register_client(
    text, text, text, text, text, text, text, text, text, text, text, text, text, text, text
);

create or replace function fn_register_client(
    p_business_name  text,
    p_country        text,
    p_contact_name   text,
    p_email          text,
    p_phone          text,
    p_company_name   text,
    p_company_short  text,
    p_base_currency  text,
    p_local_currency text,
    p_location_name  text,
    p_location_short text,
    p_location_type  text,
    p_admin_name     text,
    p_admin_email    text,
    p_username       text,
    p_password       text
) returns json language plpgsql security definer as $$
declare
    v_client_id    uuid;
    v_company_id   uuid;
    v_location_id  uuid;
    v_user_id      uuid;
    v_client_no    text;
    v_trial_end    date;
    v_notify_email text;
begin
    -- Reject duplicate email (case-insensitive) -- business/registration
    -- contact email, on ric_clients.
    if exists (
        select 1 from ric_clients
        where registration_email = lower(trim(p_email))
    ) then
        raise exception 'EMAIL_EXISTS'
            using hint = 'An account with this email already exists';
    end if;

    -- Reject duplicate admin email (case-insensitive) -- the actual login
    -- identity on rim_users. Independent of the check above: the business
    -- contact and the admin's own email are two different fields now.
    if exists (
        select 1 from rim_users
        where is_deleted = false and lower(email) = lower(trim(p_admin_email))
    ) then
        raise exception 'ADMIN_EMAIL_EXISTS'
            using hint = 'An administrator account with this email already exists';
    end if;

    -- Generate a unique client_no (SK-XXXXX)
    loop
        v_client_no := 'SK-' || lpad((floor(random() * 90000) + 10000)::int::text, 5, '0');
        exit when not exists (select 1 from ric_clients where client_no = v_client_no);
    end loop;

    -- Create client record
    insert into ric_clients (
        client_name, country, registration_email, phone,
        client_no, license_status,
        trial_start_date, trial_end_date,
        created_at
    ) values (
        trim(p_business_name), trim(p_country),
        lower(trim(p_email)), trim(p_phone),
        v_client_no, 'TRIAL',
        current_date, current_date + 30,
        now()
    ) returning id, trial_end_date into v_client_id, v_trial_end;

    -- Create company
    -- NOTE: ric_companies.company_short was renamed to company_alias by
    -- migration 006_alter_companies.sql -- this function's own insert was
    -- never updated to match (found live 2026-09-12, when it broke the
    -- QA-tenant seed script; confirmed via the live function definition
    -- that real signups have been failing on this exact error).
    insert into ric_companies (
        client_id, company_name, company_alias,
        country, base_currency, local_currency,
        created_at
    ) values (
        v_client_id,
        trim(p_company_name), upper(trim(p_company_short)),
        trim(p_country), trim(p_base_currency), trim(p_local_currency),
        now()
    ) returning id into v_company_id;

    -- Create location
    insert into ric_locations (
        client_id, company_id,
        location_name, location_short, location_type,
        created_at
    ) values (
        v_client_id, v_company_id,
        trim(p_location_name), upper(trim(p_location_short)),
        upper(trim(p_location_type)),
        now()
    ) returning id into v_location_id;

    -- Create first admin user with bcrypt password hash
    insert into rim_users (
        client_id, company_id, default_location_id,
        username, full_name, email, phone,
        password_hash, must_change_password,
        created_at
    ) values (
        v_client_id, v_company_id, v_location_id,
        lower(trim(p_username)), trim(p_admin_name),
        lower(trim(p_admin_email)), trim(p_phone),
        crypt(p_password, gen_salt('bf')), false,
        now()
    ) returning id into v_user_id;

    -- Seed modules, master menus, and grant full admin access to first user
    perform fn_seed_client_modules(v_client_id, v_company_id, v_user_id);

    -- Real bug found live 2026-09-13: no report-registration migration was
    -- ever wired into registration itself, so every new company got a menu
    -- full of reports with zero backing ric_report_definitions rows (see
    -- fn_seed_report_definitions_for_company's own header comment for the
    -- full story). NULL template = auto-pick whichever existing company
    -- currently has the most reports, so this never needs updating again
    -- as new report migrations are added.
    perform fn_seed_report_definitions_for_company(v_client_id, v_company_id, null);

    -- Same gap, four more places (found 2026-09-13): Purchase Return
    -- Reason, Stock Adjustment Reason, Incoterm, Customer/Supplier
    -- Category default values, plus a bare-minimum UOM/Brand/Color/Item-
    -- Category starter set -- see fn_seed_common_masters_for_company's
    -- own header comment for the full story.
    perform fn_seed_common_masters_for_company(v_client_id, v_company_id);

    -- Welcome email -> the new admin. Content/structure approved by the
    -- user 2026-12-11 (fuller onboarding checklist, not a bare
    -- confirmation) -- see plan_email_onboarding's own draft copy if this
    -- ever needs revisiting.
    perform fn_enqueue_email(
        v_client_id, v_company_id,
        trim(p_admin_email), trim(p_admin_name),
        format('Welcome to LiteLink ERP, %s!', trim(p_business_name)),
        format(
            '<div style="font-family:sans-serif;max-width:560px;margin:0 auto;color:#1a1a1a">'
            '<h2 style="color:#1B3A6B">Welcome to LiteLink ERP, %1$s!</h2>'
            '<p>Hi %2$s,</p>'
            '<p>Your LiteLink ERP account is ready. Here''s what you need to know:</p>'
            '<ul>'
            '<li><strong>Client ID:</strong> %3$s &mdash; use this to sign in, alongside your username/password.</li>'
            '<li><strong>Trial period:</strong> You''re on a 30-day free trial, ending %4$s.</li>'
            '</ul>'
            '<p><strong>Getting started &mdash; a quick checklist:</strong></p>'
            '<ol>'
            '<li>Complete your Accounting Setup (Chart of Accounts, tax, currency) if you haven''t already.</li>'
            '<li>Invite your team &mdash; add users under Setup &rarr; Users &amp; Permissions.</li>'
            '<li>Set up your Till/POS if you run retail checkout.</li>'
            '<li>Add your Products, Customers, and Suppliers under Master Data.</li>'
            '<li>Explore Reports once you''ve entered a few transactions.</li>'
            '</ol>'
            '<p>Questions? Reply to this email or reach us at info@litelinkerp.com.</p>'
            '<p>&mdash; The LiteLink ERP Team</p>'
            '</div>',
            trim(p_business_name), trim(p_admin_name), v_client_no, to_char(v_trial_end, 'DD Mon YYYY')
        ),
        'WELCOME'
    );

    -- Internal "new registration" notification -> whoever
    -- ric_platform_settings.notify_new_registration_email currently
    -- holds (seeded to info@litelinkerp.com, editable without a
    -- migration -- see fn_get_platform_setting).
    v_notify_email := fn_get_platform_setting('notify_new_registration_email');
    if v_notify_email is not null then
        perform fn_enqueue_email(
            v_client_id, v_company_id,
            v_notify_email, null,
            format('New registration: %s (%s)', trim(p_business_name), v_client_no),
            format(
                '<div style="font-family:sans-serif;max-width:560px;margin:0 auto;color:#1a1a1a">'
                '<h3>A new business just registered on LiteLink ERP</h3>'
                '<ul>'
                '<li><strong>Business:</strong> %1$s</li>'
                '<li><strong>Client No:</strong> %2$s</li>'
                '<li><strong>Contact:</strong> %3$s, %4$s, %5$s</li>'
                '<li><strong>Country:</strong> %6$s</li>'
                '<li><strong>Plan:</strong> TRIAL (ends %7$s)</li>'
                '<li><strong>Registered:</strong> %8$s</li>'
                '</ul>'
                '</div>',
                trim(p_business_name), v_client_no, trim(p_contact_name), lower(trim(p_email)), trim(p_phone),
                trim(p_country), to_char(v_trial_end, 'DD Mon YYYY'), to_char(now(), 'DD Mon YYYY HH24:MI')
            ),
            'NEW_REGISTRATION_NOTIFY'
        );
    end if;

    return json_build_object(
        'client_id',   v_client_id,
        'client_no',   v_client_no,
        'company_id',  v_company_id,
        'location_id', v_location_id
    );
end;
$$;
