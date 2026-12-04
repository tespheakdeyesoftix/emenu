CREATE TABLE currency_exchanges (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  from_currency TEXT NOT NULL CHECK (from_currency IN ('USD','KHR')),
  to_currency TEXT NOT NULL CHECK (to_currency IN ('USD','KHR') AND to_currency<>from_currency),
  exchange_rate REAL NOT NULL CHECK (typeof(exchange_rate) IN ('integer','real') AND exchange_rate BETWEEN 0.000000001 AND 1000000000),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  created_by TEXT NOT NULL,
  created_by_name TEXT NOT NULL,
  idempotency_key TEXT NOT NULL,
  UNIQUE (business_id,idempotency_key)
);

CREATE INDEX idx_currency_exchange_latest ON currency_exchanges(business_id,created_at DESC);

CREATE TRIGGER currency_exchange_no_update BEFORE UPDATE ON currency_exchanges BEGIN
  SELECT RAISE(ABORT,'CURRENCY_EXCHANGE_APPEND_ONLY');
END;
CREATE TRIGGER currency_exchange_no_delete BEFORE DELETE ON currency_exchanges
WHEN EXISTS (SELECT 1 FROM businesses WHERE id=OLD.business_id) BEGIN
  SELECT RAISE(ABORT,'CURRENCY_EXCHANGE_APPEND_ONLY');
END;
