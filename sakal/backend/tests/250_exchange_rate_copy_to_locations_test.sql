-- ============================================================
-- 250_exchange_rate_copy_to_locations_test.sql — copying a date's exchange rates
-- to chosen locations: skip-existing vs overwrite, inactive/source locations
-- ignored, a deleted target rate revived, clear errors, server-side permission.
-- ============================================================

BEGIN;

CREATE TEMP TABLE test_results (n SERIAL PRIMARY KEY, result TEXT);

SELECT plan(9);

DO $$
DECLARE
  v_client  uuid := '00000000-0000-0000-0250-000000000001';
  v_company uuid := '00000000-0000-0000-0250-000000000002';
  v_src     uuid := '00000000-0000-0000-0250-000000000003';
  v_loc_a   uuid := '00000000-0000-0000-0250-000000000004';
  v_loc_b   uuid := '00000000-0000-0000-0250-000000000005';
  v_loc_off uuid := '00000000-0000-0000-0250-000000000006';
  v_user    uuid := '00000000-0000-0000-0250-000000000007';
  v_module  uuid := '00000000-0000-0000-0250-000000000008';
BEGIN
  INSERT INTO ric_clients (id, client_name, is_active, is_deleted, created_at)
  VALUES (v_client, 'TEST250', true, false, now()) ON CONFLICT (id) DO NOTHING;
  INSERT INTO ric_companies (id, client_id, company_name, base_currency, local_currency, is_active, is_deleted, created_at)
  VALUES (v_company, v_client, 'TEST250 CO', 'USD', 'CDF', true, false, now()) ON CONFLICT (id) DO NOTHING;
  INSERT INTO ric_locations (id, client_id, company_id, location_name, location_short, is_active, is_deleted, created_at)
  VALUES (v_src,     v_client, v_company, 'Head Office', 'HO',   true,  false, now()),
         (v_loc_a,   v_client, v_company, 'Shop A',      'SHPA', true,  false, now()),
         (v_loc_b,   v_client, v_company, 'Shop B',      'SHPB', true,  false, now()),
         (v_loc_off, v_client, v_company, 'Closed Shop', 'SHPX', false, false, now())
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO rim_users (id, client_id, company_id, username, full_name, password_hash, is_active, is_deleted, created_at)
  VALUES (v_user, v_client, v_company, 'test250_user', 'Test250 User', crypt('pw', gen_salt('bf')), true, false, now())
  ON CONFLICT (id) DO NOTHING;

  -- Head Office: two pairs for 2026-07-01. Shop A already has its own USD->CDF.
  INSERT INTO rim_exchange_rates (client_id, company_id, location_id, rate_date, from_currency, to_currency,
                                  buying_rate, selling_rate, exchange_rate, source, created_by)
  VALUES (v_client, v_company, v_src,   '2026-07-01', 'USD', 'CDF', 2800, 2850, 2825, 'MANUAL', v_user),
         (v_client, v_company, v_src,   '2026-07-01', 'USD', 'EUR', 0.9,  0.92, 0.91, 'MANUAL', v_user),
         (v_client, v_company, v_loc_a, '2026-07-01', 'USD', 'CDF', 2690, 2710, 2700, 'MANUAL', v_user);

  PERFORM set_config('pgtap.v_client', v_client::text, false);
  PERFORM set_config('pgtap.v_company', v_company::text, false);
  PERFORM set_config('pgtap.v_src', v_src::text, false);
  PERFORM set_config('pgtap.v_a', v_loc_a::text, false);
  PERFORM set_config('pgtap.v_b', v_loc_b::text, false);
  PERFORM set_config('pgtap.v_off', v_loc_off::text, false);
  INSERT INTO ric_system_modules (id, client_id, company_id, module_code, module_name)
  VALUES (v_module, v_client, v_company, 'FN', 'Finance')
  ON CONFLICT (client_id, company_id, module_code) DO NOTHING;
  INSERT INTO ric_master_menus (client_id, company_id, module_id, feature_code, feature_name, screen_name, approve_allowed)
  VALUES (v_client, v_company, v_module, 'FN-EX', 'Exchange Rates', '/finance/exchange-rates', true)
  ON CONFLICT (client_id, company_id, feature_code) DO NOTHING;

  PERFORM set_config('pgtap.v_user', v_user::text, false);
  PERFORM set_config('pgtap.v_module', v_module::text, false);
END $$ LANGUAGE plpgsql;

-- 1-2: skip existing — A keeps its own CDF rate, gets EUR; B gets both; the
-- source and the inactive location in the list are ignored.
DO $$ BEGIN
  PERFORM set_config('pgtap.r1', fn_copy_exchange_rates_to_locations(
    current_setting('pgtap.v_client')::uuid, current_setting('pgtap.v_company')::uuid,
    current_setting('pgtap.v_src')::uuid, '2026-07-01',
    ARRAY[current_setting('pgtap.v_src'), current_setting('pgtap.v_a'), current_setting('pgtap.v_b'), current_setting('pgtap.v_off')]::uuid[],
    true, current_setting('pgtap.v_user')::uuid)::text, false);
END $$ LANGUAGE plpgsql;

INSERT INTO test_results (result) SELECT is(current_setting('pgtap.r1')::jsonb,
  '{"locations": 2, "written": 3, "skipped": 1}'::jsonb,
  'ok 1 — skip-existing: 2 target locations, 3 rates written, 1 existing rate skipped');

INSERT INTO test_results (result) SELECT ok(
  (SELECT exchange_rate FROM rim_exchange_rates WHERE location_id = current_setting('pgtap.v_a')::uuid
      AND rate_date = '2026-07-01' AND to_currency = 'CDF') = 2700
  AND (SELECT count(*) FROM rim_exchange_rates WHERE location_id = current_setting('pgtap.v_b')::uuid AND rate_date = '2026-07-01') = 2
  AND NOT EXISTS (SELECT 1 FROM rim_exchange_rates WHERE location_id = current_setting('pgtap.v_off')::uuid),
  'ok 2 — Shop A keeps its own rate, Shop B gets both pairs, the closed shop gets nothing');

-- 3: overwrite — Shop A's own rate replaced.
DO $$ BEGIN
  PERFORM set_config('pgtap.r3', fn_copy_exchange_rates_to_locations(
    current_setting('pgtap.v_client')::uuid, current_setting('pgtap.v_company')::uuid,
    current_setting('pgtap.v_src')::uuid, '2026-07-01', ARRAY[current_setting('pgtap.v_a')]::uuid[],
    false, current_setting('pgtap.v_user')::uuid)::text, false);
END $$ LANGUAGE plpgsql;

INSERT INTO test_results (result) SELECT ok(
  current_setting('pgtap.r3')::jsonb = '{"locations": 1, "written": 2, "skipped": 0}'::jsonb
  AND (SELECT exchange_rate FROM rim_exchange_rates WHERE location_id = current_setting('pgtap.v_a')::uuid
         AND rate_date = '2026-07-01' AND to_currency = 'CDF') = 2825,
  'ok 3 — overwrite replaces the target''s existing rate');

-- 4: a deleted target rate counts as missing and is revived.
DO $$ BEGIN
  UPDATE rim_exchange_rates SET is_deleted = true, exchange_rate = 1
   WHERE location_id = current_setting('pgtap.v_b')::uuid AND to_currency = 'CDF';
  PERFORM set_config('pgtap.r4', fn_copy_exchange_rates_to_locations(
    current_setting('pgtap.v_client')::uuid, current_setting('pgtap.v_company')::uuid,
    current_setting('pgtap.v_src')::uuid, '2026-07-01', ARRAY[current_setting('pgtap.v_b')]::uuid[],
    true, current_setting('pgtap.v_user')::uuid)::text, false);
END $$ LANGUAGE plpgsql;

INSERT INTO test_results (result) SELECT ok(
  current_setting('pgtap.r4')::jsonb = '{"locations": 1, "written": 1, "skipped": 1}'::jsonb
  AND (SELECT NOT is_deleted AND exchange_rate = 2825 FROM rim_exchange_rates
        WHERE location_id = current_setting('pgtap.v_b')::uuid AND to_currency = 'CDF'),
  'ok 4 — a deleted target rate is revived with the copied value');

-- 5: the copied rate is what fn_get_exchange_rate now returns at the target.
INSERT INTO test_results (result) SELECT is(
  fn_get_exchange_rate(current_setting('pgtap.v_company')::uuid, current_setting('pgtap.v_b')::uuid, 'USD', 'EUR', '2026-07-01'),
  0.91::numeric, 'ok 5 — the target location now resolves the copied rate');

-- 6-7: clear errors.
INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_copy_exchange_rates_to_locations(%L, %L, %L, '2026-07-01', ARRAY[%L, %L]::uuid[], true, %L) $$,
         current_setting('pgtap.v_client'), current_setting('pgtap.v_company'), current_setting('pgtap.v_src'),
         current_setting('pgtap.v_src'), current_setting('pgtap.v_off'), current_setting('pgtap.v_user')),
  'P0001', 'NO_TARGET_LOCATIONS', 'ok 6 — only the source / a closed location chosen is refused');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_copy_exchange_rates_to_locations(%L, %L, %L, '2026-07-05', ARRAY[%L]::uuid[], true, %L) $$,
         current_setting('pgtap.v_client'), current_setting('pgtap.v_company'), current_setting('pgtap.v_src'),
         current_setting('pgtap.v_a'), current_setting('pgtap.v_user')),
  'P0001', 'NO_RATES_TO_COPY', 'ok 7 — a date with no saved rates at the source is refused');

-- 8-9: server-side permission (add/edit rights on Exchange Rates, FN-EX).
DO $$
DECLARE v_err text;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('user_id', current_setting('pgtap.v_user'))::text, true);
  BEGIN
    PERFORM fn_copy_exchange_rates_to_locations(
      current_setting('pgtap.v_client')::uuid, current_setting('pgtap.v_company')::uuid,
      current_setting('pgtap.v_src')::uuid, '2026-07-01', ARRAY[current_setting('pgtap.v_a')]::uuid[],
      true, current_setting('pgtap.v_user')::uuid);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  PERFORM set_config('pgtap.t8', coalesce(v_err, '')::text, false);

  INSERT INTO ric_user_menus (client_id, company_id, user_id, module_id, feature_code, view_allowed, add_allowed, edit_allowed, approve_allowed)
  VALUES (current_setting('pgtap.v_client')::uuid, current_setting('pgtap.v_company')::uuid,
          current_setting('pgtap.v_user')::uuid, current_setting('pgtap.v_module')::uuid, 'FN-EX', true, false, true, false);
  v_err := NULL;
  BEGIN
    PERFORM fn_copy_exchange_rates_to_locations(
      current_setting('pgtap.v_client')::uuid, current_setting('pgtap.v_company')::uuid,
      current_setting('pgtap.v_src')::uuid, '2026-07-01', ARRAY[current_setting('pgtap.v_a')]::uuid[],
      true, current_setting('pgtap.v_user')::uuid);
  EXCEPTION WHEN OTHERS THEN v_err := SQLERRM;
  END;
  PERFORM set_config('pgtap.t9', coalesce(v_err, 'none')::text, false);
  PERFORM set_config('request.jwt.claims', '', true);
END $$ LANGUAGE plpgsql;

INSERT INTO test_results (result) SELECT ok(current_setting('pgtap.t8') LIKE '%COPY_NOT_PERMITTED%',
  'ok 8 — a user without add/edit rights on Exchange Rates is refused by the function itself');
INSERT INTO test_results (result) SELECT is(current_setting('pgtap.t9'), 'none',
  'ok 9 — the same user with edit rights (no approve) can copy');

SELECT n, result FROM test_results ORDER BY n;

ROLLBACK;
