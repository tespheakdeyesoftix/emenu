ALTER TABLE branches ADD COLUMN tax_settings_json TEXT NOT NULL
  DEFAULT '{"tax_rules":[],"default_tax_rule_id":null}' CHECK (json_valid(tax_settings_json));
ALTER TABLE branches ADD COLUMN tax_settings_revision INTEGER NOT NULL DEFAULT 0
  CHECK (tax_settings_revision >= 0);
