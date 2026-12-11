ALTER TABLE products ADD COLUMN product_type TEXT NOT NULL DEFAULT 'standard'
  CHECK (product_type IN ('standard','raw_material','recipe_item','finished_product','bundle','service','voucher'));

ALTER TABLE products ADD COLUMN service_duration_min INTEGER
  CHECK (service_duration_min IS NULL OR
    (typeof(service_duration_min)='integer' AND service_duration_min>0 AND service_duration_min<=9007199254740991));
