-- Layouts are shared by every POS profile using the same table group.
ALTER TABLE table_groups ADD COLUMN table_layout_config TEXT
  CHECK (table_layout_config IS NULL OR
    (json_valid(table_layout_config) AND json_type(table_layout_config) = 'object'));
ALTER TABLE table_groups ADD COLUMN table_layout_revision INTEGER NOT NULL DEFAULT 0;
