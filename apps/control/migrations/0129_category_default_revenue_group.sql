-- Optional category defaults; products keep their own saved revenue groups.
ALTER TABLE categories ADD COLUMN default_revenue_group TEXT;
CREATE INDEX idx_categories_default_revenue_group ON categories(business_id,default_revenue_group);
CREATE TRIGGER category_default_revenue_group_insert BEFORE INSERT ON categories
WHEN NEW.default_revenue_group IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM businesses business,json_each(business.selling_settings_json,'$.revenue_groups') item
  WHERE business.id=NEW.business_id AND json_extract(item.value,'$.id')=NEW.default_revenue_group
    AND json_extract(item.value,'$.enabled')=1)
BEGIN SELECT RAISE(ABORT,'CATEGORY_DEFAULT_REVENUE_GROUP_CHANGED'); END;
CREATE TRIGGER category_default_revenue_group_update BEFORE UPDATE OF default_revenue_group,business_id ON categories
WHEN NEW.default_revenue_group IS NOT NULL
  AND (NEW.default_revenue_group IS NOT OLD.default_revenue_group OR NEW.business_id IS NOT OLD.business_id)
  AND NOT EXISTS (
    SELECT 1 FROM businesses business,json_each(business.selling_settings_json,'$.revenue_groups') item
    WHERE business.id=NEW.business_id AND json_extract(item.value,'$.id')=NEW.default_revenue_group
      AND json_extract(item.value,'$.enabled')=1)
BEGIN SELECT RAISE(ABORT,'CATEGORY_DEFAULT_REVENUE_GROUP_CHANGED'); END;
