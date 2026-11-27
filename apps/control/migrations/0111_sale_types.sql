ALTER TABLE businesses ADD COLUMN selling_settings_json TEXT NOT NULL DEFAULT '{"sale_types":[{"code":"dine_in","name":"Dine In","enabled":true,"sort_order":0},{"code":"take_away","name":"Take Away","enabled":true,"sort_order":1},{"code":"delivery","name":"Delivery","enabled":true,"sort_order":2},{"code":"pickup","name":"Pickup","enabled":true,"sort_order":3}]}'
  CHECK (json_valid(selling_settings_json) AND json_type(selling_settings_json)='object');
ALTER TABLE sales ADD COLUMN sale_type TEXT NOT NULL DEFAULT 'dine_in'
  CHECK (length(sale_type) BETWEEN 1 AND 40 AND sale_type NOT GLOB '*[^a-z0-9_]*');
UPDATE pos_profiles SET config_json=json_set(config_json,'$.default_sale_type','dine_in'),
  pending_config_json=CASE WHEN pending_config_json IS NULL THEN NULL
    ELSE json_set(pending_config_json,'$.default_sale_type','dine_in') END,
  version=version+1;
CREATE INDEX idx_pos_sale_type_history ON sales(business_id,sale_type,business_date);
