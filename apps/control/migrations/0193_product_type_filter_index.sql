CREATE INDEX IF NOT EXISTS idx_products_visible_type_order
ON products(business_id,product_type,COALESCE(NULLIF(name_km,''),name) COLLATE NOCASE,id)
WHERE deleted_at IS NULL;
