CREATE UNIQUE INDEX IF NOT EXISTS idx_sales_business_invoice ON sales(business_id,id);
CREATE TABLE sale_invoice_shares (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  sale_id TEXT NOT NULL,
  token_hash TEXT NOT NULL UNIQUE,
  format TEXT NOT NULL CHECK (format IN ('a4','a5','tax')),
  locale TEXT NOT NULL CHECK (locale IN ('en','km')),
  snapshot_json TEXT NOT NULL CHECK (json_valid(snapshot_json)),
  created_by TEXT NOT NULL,
  created_at INTEGER NOT NULL DEFAULT (unixepoch()),
  expires_at INTEGER NOT NULL,
  revoked_at INTEGER,
  FOREIGN KEY (business_id,sale_id) REFERENCES sales(business_id,id) ON DELETE CASCADE,
  CHECK (expires_at>created_at)
);
CREATE INDEX idx_sale_invoice_shares_sale ON sale_invoice_shares(business_id,sale_id,created_at DESC);
