ALTER TABLE branches ADD COLUMN spa_commission_settings_json TEXT NOT NULL
  DEFAULT '{"currency":null,"standard_rates":[],"overtime_rates":[]}'
  CHECK (json_valid(spa_commission_settings_json)
    AND json_type(spa_commission_settings_json) = 'object'
    AND COALESCE(json_type(spa_commission_settings_json,'$.standard_rates') = 'array', 0)
    AND COALESCE(json_type(spa_commission_settings_json,'$.overtime_rates') = 'array', 0)
    AND (json_extract(spa_commission_settings_json,'$.currency') IS NULL
      OR json_extract(spa_commission_settings_json,'$.currency') IN ('USD','KHR')));
