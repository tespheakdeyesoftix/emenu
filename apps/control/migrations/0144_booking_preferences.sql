ALTER TABLE businesses ADD COLUMN booking_settings_json TEXT NOT NULL DEFAULT '{}'
  CHECK (json_valid(booking_settings_json) AND json_type(booking_settings_json) = 'object');
