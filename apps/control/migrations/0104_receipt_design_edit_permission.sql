ALTER TABLE memberships ADD COLUMN can_edit_receipt_designs INTEGER NOT NULL DEFAULT 0
  CHECK (can_edit_receipt_designs IN (0, 1));
