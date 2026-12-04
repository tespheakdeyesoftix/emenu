ALTER TABLE branches ADD COLUMN pos_feature_setting TEXT NOT NULL DEFAULT '{}'
  CHECK (json_valid(pos_feature_setting) AND json_type(pos_feature_setting) = 'object');
