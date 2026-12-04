-- Keep the original decimal and its business-currency reciprocal alongside the
-- legacy numeric rate. Existing append-only entries retain their saved values.
ALTER TABLE currency_exchanges ADD COLUMN exchange_rate_decimal TEXT;
ALTER TABLE currency_exchanges ADD COLUMN inverse_rate_decimal TEXT;
