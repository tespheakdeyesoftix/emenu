CREATE INDEX IF NOT EXISTS idx_products_visible_price_order
ON products(business_id, COALESCE(NULLIF(name_km,''),name) COLLATE NOCASE, id)
WHERE deleted_at IS NULL;
