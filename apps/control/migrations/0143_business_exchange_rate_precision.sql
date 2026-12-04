-- Use the exact business quote for registers without a POS-specific rate.
ALTER TABLE businesses ADD COLUMN secondary_exchange_rate_decimal TEXT;
