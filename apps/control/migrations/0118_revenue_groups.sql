-- Shared business revenue groups and immutable sale-line classifications.
UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.revenue_groups',json('[{"id":"general","name":"General","enabled":true}]'))
WHERE json_type(selling_settings_json,'$.revenue_groups') IS NULL;
CREATE TRIGGER business_default_revenue_groups AFTER INSERT ON businesses
WHEN json_type(NEW.selling_settings_json,'$.revenue_groups') IS NULL
BEGIN
  UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.revenue_groups',json('[{"id":"general","name":"General","enabled":true}]')) WHERE id=NEW.id;
END;
ALTER TABLE products ADD COLUMN revenue_group TEXT NOT NULL DEFAULT 'general';
ALTER TABLE sale_products ADD COLUMN revenue_group TEXT;
UPDATE sale_products SET revenue_group='general' WHERE revenue_group IS NULL;
CREATE INDEX idx_products_revenue_group ON products(business_id,revenue_group);
CREATE INDEX idx_sale_products_revenue_group ON sale_products(revenue_group,sale_id);
CREATE TRIGGER sale_product_revenue_group_insert AFTER INSERT ON sale_products
WHEN NEW.revenue_group IS NULL
BEGIN
  UPDATE sale_products SET revenue_group=COALESCE((SELECT product.revenue_group FROM products product JOIN sales sale
    ON sale.business_id=product.business_id WHERE product.id=NEW.product_id AND sale.id=NEW.sale_id),'general') WHERE id=NEW.id;
END;
CREATE TRIGGER sale_product_revenue_group_product_change AFTER UPDATE OF product_id ON sale_products
WHEN NEW.product_id IS NOT OLD.product_id
BEGIN
  UPDATE sale_products SET revenue_group=COALESCE((SELECT product.revenue_group FROM products product JOIN sales sale
    ON sale.business_id=product.business_id WHERE product.id=NEW.product_id AND sale.id=NEW.sale_id),'general') WHERE id=NEW.id;
END;
CREATE TRIGGER product_revenue_group_insert BEFORE INSERT ON products
WHEN NOT EXISTS (SELECT 1 FROM businesses business,json_each(business.selling_settings_json,'$.revenue_groups') item
  WHERE business.id=NEW.business_id AND json_extract(item.value,'$.id')=NEW.revenue_group
    AND json_extract(item.value,'$.enabled')=1)
BEGIN SELECT RAISE(ABORT,'PRODUCT_REVENUE_GROUP_CHANGED'); END;
CREATE TRIGGER product_revenue_group_update BEFORE UPDATE OF revenue_group ON products
WHEN NEW.revenue_group IS NOT OLD.revenue_group AND NOT EXISTS (
  SELECT 1 FROM businesses business,json_each(business.selling_settings_json,'$.revenue_groups') item
  WHERE business.id=NEW.business_id AND json_extract(item.value,'$.id')=NEW.revenue_group
    AND json_extract(item.value,'$.enabled')=1)
BEGIN SELECT RAISE(ABORT,'PRODUCT_REVENUE_GROUP_CHANGED'); END;
