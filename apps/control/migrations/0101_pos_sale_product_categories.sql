ALTER TABLE sale_products ADD COLUMN category_id TEXT;
ALTER TABLE sale_products ADD COLUMN category_name TEXT;

-- Older lines have no category snapshot. Use the category still available in the catalog.
UPDATE sale_products AS l SET (category_id, category_name) = (
  SELECT c.id, COALESCE(NULLIF(c.name_km,''), c.name)
  FROM sales s JOIN products p ON p.business_id=s.business_id AND p.id=l.product_id
  JOIN categories c ON c.business_id=p.business_id AND c.id=p.category_id
  WHERE s.id=l.sale_id
);

CREATE TRIGGER pos_snapshot_product_category AFTER INSERT ON sale_products
WHEN NEW.category_id IS NULL
BEGIN
  UPDATE sale_products SET (category_id, category_name) = (
    SELECT c.id, COALESCE(NULLIF(c.name_km,''), c.name)
    FROM sales s JOIN products p ON p.business_id=s.business_id AND p.id=NEW.product_id
    JOIN categories c ON c.business_id=p.business_id AND c.id=p.category_id
    WHERE s.id=NEW.sale_id
  ) WHERE id=NEW.id;
END;

CREATE TRIGGER pos_replace_product_category AFTER UPDATE OF product_id ON sale_products
WHEN OLD.product_id <> NEW.product_id
BEGIN
  UPDATE sale_products SET (category_id, category_name) = (
    SELECT c.id, COALESCE(NULLIF(c.name_km,''), c.name)
    FROM sales s JOIN products p ON p.business_id=s.business_id AND p.id=NEW.product_id
    JOIN categories c ON c.business_id=p.business_id AND c.id=p.category_id
    WHERE s.id=NEW.sale_id
  ) WHERE id=NEW.id;
END;
