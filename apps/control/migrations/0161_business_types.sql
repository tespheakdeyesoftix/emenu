-- ADD COLUMN defaults backfill existing businesses and branches as Restaurant
-- when this migration is applied locally or remotely. No option catalogue table.
ALTER TABLE businesses ADD COLUMN business_type TEXT NOT NULL DEFAULT 'Restaurant';
ALTER TABLE businesses ADD COLUMN business_type_group TEXT NOT NULL DEFAULT 'food_beverage';
ALTER TABLE branches ADD COLUMN business_type TEXT NOT NULL DEFAULT 'Restaurant';
ALTER TABLE branches ADD COLUMN business_type_group TEXT NOT NULL DEFAULT 'food_beverage';

-- The first branch starts with its business's classification. Branches can then
-- be classified independently through Super Admin (e.g. a hotel's restaurant).
DROP TRIGGER business_default_branch;
CREATE TRIGGER business_default_branch AFTER INSERT ON businesses
BEGIN
  INSERT INTO branches (id,business_id,slug,name,address,phone,map_url,latitude,longitude,order_radius_meters,is_default,business_type,business_type_group)
  VALUES ('br_' || lower(hex(randomblob(16))),NEW.id,'main',NEW.name,NEW.address,NEW.phone,NEW.map_url,
    CASE WHEN NEW.longitude IS NOT NULL THEN NEW.latitude END,
    CASE WHEN NEW.latitude IS NOT NULL THEN NEW.longitude END,NEW.order_radius_meters,1,NEW.business_type,NEW.business_type_group);
END;
