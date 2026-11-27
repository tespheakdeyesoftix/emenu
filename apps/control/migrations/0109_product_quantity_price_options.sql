ALTER TABLE products ADD COLUMN allow_append_quantity INTEGER NOT NULL DEFAULT 1
  CHECK (allow_append_quantity IN (0,1));
ALTER TABLE products ADD COLUMN is_open_quantity INTEGER NOT NULL DEFAULT 0
  CHECK (is_open_quantity IN (0,1));
ALTER TABLE products ADD COLUMN is_open_price INTEGER NOT NULL DEFAULT 0
  CHECK (is_open_price IN (0,1));
