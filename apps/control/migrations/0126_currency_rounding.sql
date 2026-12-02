ALTER TABLE sales ADD COLUMN currency_rounding_minor INTEGER NOT NULL DEFAULT 0;
ALTER TABLE sales ADD COLUMN currency_rounding_rule TEXT;
