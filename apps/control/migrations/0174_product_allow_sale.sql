ALTER TABLE products ADD COLUMN allow_sale INTEGER NOT NULL DEFAULT 1
  CHECK (allow_sale IN (0, 1));
