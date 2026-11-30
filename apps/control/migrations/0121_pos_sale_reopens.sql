CREATE TABLE pos_sale_reopens (
  sale_id TEXT NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
  paid_revision INTEGER NOT NULL,
  reopened_at TEXT NOT NULL,
  reopened_by TEXT NOT NULL,
  reason TEXT NOT NULL,
  paid_snapshot_json TEXT NOT NULL CHECK (json_valid(paid_snapshot_json)),
  PRIMARY KEY (sale_id, paid_revision)
);
ALTER TABLE sale_payments ADD COLUMN cancelled_at_revision INTEGER;
CREATE VIEW active_sale_payments AS SELECT * FROM sale_payments WHERE cancelled_at_revision IS NULL;
