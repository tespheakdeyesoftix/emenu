-- Module visibility overrides page visibility without erasing page selections.
ALTER TABLE businesses ADD COLUMN disabled_control_modules_json TEXT NOT NULL DEFAULT '[]'
  CHECK (json_valid(disabled_control_modules_json) AND json_type(disabled_control_modules_json)='array');
