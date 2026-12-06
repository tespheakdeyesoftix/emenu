ALTER TABLE employee ADD COLUMN allow_pos_assignment INTEGER NOT NULL DEFAULT 0
  CHECK (allow_pos_assignment IN (0,1));
