ALTER TABLE products ADD COLUMN require_select_employee INTEGER NOT NULL DEFAULT 0
  CHECK (require_select_employee IN (0,1));
