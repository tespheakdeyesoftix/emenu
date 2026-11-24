ALTER TABLE sales ADD COLUMN split_root_id TEXT;
ALTER TABLE sales ADD COLUMN split_rounding_minor INTEGER NOT NULL DEFAULT 0;

CREATE TABLE pos_bill_splits (
  root_id TEXT PRIMARY KEY NOT NULL REFERENCES sales(id) ON DELETE CASCADE,
  original_json TEXT NOT NULL CHECK (json_valid(original_json)),
  manifest_json TEXT NOT NULL CHECK (json_valid(manifest_json))
);
