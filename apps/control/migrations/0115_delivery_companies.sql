-- Delivery companies are business-owned JSON master data; sales keep the stable ID.
UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.delivery_companies',json('[]'))
WHERE json_type(selling_settings_json,'$.delivery_companies') IS NULL;
ALTER TABLE sales ADD COLUMN delivery_company TEXT;
CREATE INDEX idx_sales_delivery_company ON sales(business_id,delivery_company) WHERE delivery_company IS NOT NULL;
