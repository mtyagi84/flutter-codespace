-- ============================================================
-- 251: Cash sale currency — company setting (Quick Invoice + POS)
-- ============================================================
-- Until now a cash sale on Quick Invoice and POS was always raised in the
-- company's LOCAL currency. That suits DRC (books in USD = base, the
-- government requires invoices in CDF = local) but not a Zambian company that
-- keeps books in ZMW (base) and uses USD only as a second reporting currency
-- (local): its cash invoices came out in USD.
--
-- ric_companies.cash_sale_currency:
--   'BASE'  — cash sales are raised in the base currency (default for new
--             companies).
--   'LOCAL' — cash sales are raised in the local currency (DRC-style).
-- Existing companies are set to 'LOCAL' so their behaviour does not change.
-- Credit sales and back-office invoices are unaffected (they follow the
-- customer's currency / the user's choice).
-- ============================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_name = 'ric_companies' AND column_name = 'cash_sale_currency'
    ) THEN
        ALTER TABLE ric_companies ADD COLUMN cash_sale_currency TEXT;
        UPDATE ric_companies SET cash_sale_currency = 'LOCAL';
        ALTER TABLE ric_companies ALTER COLUMN cash_sale_currency SET DEFAULT 'BASE';
        ALTER TABLE ric_companies ALTER COLUMN cash_sale_currency SET NOT NULL;
        ALTER TABLE ric_companies ADD CONSTRAINT chk_ric_companies_cash_sale_currency
            CHECK (cash_sale_currency IN ('BASE', 'LOCAL'));
    END IF;
END $$;
