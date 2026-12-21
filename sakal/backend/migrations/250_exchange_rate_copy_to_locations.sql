-- =============================================================================
-- 250 — Exchange Rates: copy a date's rates to CHOSEN locations
-- =============================================================================
-- Exchange rates are per location (fn_get_exchange_rate raises when a location has
-- none), so a multi-shop company must enter or copy the day's rate everywhere.
-- Until now the screen could only copy to ALL other locations, overwriting them
-- (fn_replicate_exchange_rates), or fill only the ones without a rate on a
-- date's first save (fn_replicate_exchange_rates_new_only).
--
-- fn_copy_exchange_rates_to_locations covers both, for a chosen list:
--   * p_to_locations — the target locations (the source location is ignored if
--     included); only active, non-deleted locations of the same company count.
--   * p_skip_existing — true: a currency pair the target already has for that
--     date is left alone; false: it is overwritten.
--   * A soft-deleted target row is revived on overwrite (the old upserts updated
--     it but left it deleted, so the copy silently had no effect there).
--   * Server-side permission: the same right that lets a user SAVE rates on the
--     Exchange Rates screen (add or edit on FN-EX), read from the JWT's own
--     user_id — copying is saving the rate at more locations. (Not approve: the
--     FN-EX menu is seeded without an approve capability, so approve could never
--     be granted — the old "Copy to All Locations" button, gated on approve, was
--     never visible to anyone.) No JWT (direct SQL / pgTAP) = nothing to enforce,
--     same trust boundary as fn_check_approve_permission.
-- Returns {"locations": n, "written": n, "skipped": n}.
--
-- The two older functions stay (unchanged) for any caller still using them.
-- =============================================================================

CREATE OR REPLACE FUNCTION fn_copy_exchange_rates_to_locations(
    p_client_id      UUID,
    p_company_id     UUID,
    p_from_location  UUID,
    p_rate_date      DATE,
    p_to_locations   UUID[],
    p_skip_existing  BOOLEAN,
    p_copied_by      UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_targets    UUID[];
    v_candidates INTEGER;
    v_written    INTEGER;
    v_jwt_user   UUID;
    v_allowed    BOOLEAN;
BEGIN
    BEGIN
        v_jwt_user := (current_setting('request.jwt.claims', true)::json->>'user_id')::uuid;
    EXCEPTION WHEN OTHERS THEN
        v_jwt_user := NULL;
    END;
    IF v_jwt_user IS NOT NULL THEN
        SELECT um.add_allowed OR um.edit_allowed INTO v_allowed
          FROM ric_user_menus um
         WHERE um.client_id = p_client_id AND um.company_id = p_company_id AND um.user_id = v_jwt_user
           AND um.feature_code = 'FN-EX' AND um.is_active AND NOT um.is_deleted;
        IF v_allowed IS NOT TRUE THEN
            RAISE EXCEPTION 'COPY_NOT_PERMITTED'
                USING DETAIL = 'You do not have permission to change Exchange Rates.';
        END IF;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM rim_exchange_rates
         WHERE client_id = p_client_id AND company_id = p_company_id
           AND location_id = p_from_location AND rate_date = p_rate_date AND is_deleted = false
    ) THEN
        RAISE EXCEPTION 'NO_RATES_TO_COPY'
            USING DETAIL = format('There are no saved rates for %s at this location to copy. Save them first.',
                                  to_char(p_rate_date, 'DD Mon YYYY'));
    END IF;

    SELECT coalesce(array_agg(loc.id), '{}') INTO v_targets
      FROM ric_locations loc
     WHERE loc.client_id = p_client_id AND loc.company_id = p_company_id
       AND loc.id = ANY (coalesce(p_to_locations, '{}'))
       AND loc.id <> p_from_location
       AND loc.is_active AND NOT loc.is_deleted;

    IF cardinality(v_targets) = 0 THEN
        RAISE EXCEPTION 'NO_TARGET_LOCATIONS'
            USING DETAIL = 'Choose at least one other active location to copy the rates to.';
    END IF;

    SELECT count(*) INTO v_candidates
      FROM rim_exchange_rates er
     CROSS JOIN unnest(v_targets) AS t(location_id)
     WHERE er.client_id = p_client_id AND er.company_id = p_company_id
       AND er.location_id = p_from_location AND er.rate_date = p_rate_date AND er.is_deleted = false;

    IF p_skip_existing THEN
        INSERT INTO rim_exchange_rates (client_id, company_id, location_id, rate_date, from_currency, to_currency,
                                        buying_rate, selling_rate, exchange_rate, source, created_by, updated_by)
        SELECT p_client_id, p_company_id, t.location_id, p_rate_date, er.from_currency, er.to_currency,
               er.buying_rate, er.selling_rate, er.exchange_rate, 'MANUAL', p_copied_by, p_copied_by
          FROM rim_exchange_rates er
         CROSS JOIN unnest(v_targets) AS t(location_id)
         WHERE er.client_id = p_client_id AND er.company_id = p_company_id
           AND er.location_id = p_from_location AND er.rate_date = p_rate_date AND er.is_deleted = false
        ON CONFLICT (client_id, company_id, location_id, rate_date, from_currency, to_currency)
        DO UPDATE SET
            buying_rate   = excluded.buying_rate,
            selling_rate  = excluded.selling_rate,
            exchange_rate = excluded.exchange_rate,
            source        = 'MANUAL',
            is_deleted    = false,
            updated_at    = now(),
            updated_by    = p_copied_by
        -- "existing" means a live rate; a deleted row is treated as missing.
        WHERE rim_exchange_rates.is_deleted;
    ELSE
        INSERT INTO rim_exchange_rates (client_id, company_id, location_id, rate_date, from_currency, to_currency,
                                        buying_rate, selling_rate, exchange_rate, source, created_by, updated_by)
        SELECT p_client_id, p_company_id, t.location_id, p_rate_date, er.from_currency, er.to_currency,
               er.buying_rate, er.selling_rate, er.exchange_rate, 'MANUAL', p_copied_by, p_copied_by
          FROM rim_exchange_rates er
         CROSS JOIN unnest(v_targets) AS t(location_id)
         WHERE er.client_id = p_client_id AND er.company_id = p_company_id
           AND er.location_id = p_from_location AND er.rate_date = p_rate_date AND er.is_deleted = false
        ON CONFLICT (client_id, company_id, location_id, rate_date, from_currency, to_currency)
        DO UPDATE SET
            buying_rate   = excluded.buying_rate,
            selling_rate  = excluded.selling_rate,
            exchange_rate = excluded.exchange_rate,
            source        = 'MANUAL',
            is_deleted    = false,
            updated_at    = now(),
            updated_by    = p_copied_by;
    END IF;
    GET DIAGNOSTICS v_written = ROW_COUNT;

    RETURN jsonb_build_object('locations', cardinality(v_targets), 'written', v_written,
                              'skipped', v_candidates - v_written);
END $$;

GRANT EXECUTE ON FUNCTION fn_copy_exchange_rates_to_locations(UUID, UUID, UUID, DATE, UUID[], BOOLEAN, UUID) TO authenticated;
