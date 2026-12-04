-- Older registration Workers insert a business and its new default price
-- list in that order within one D1 batch. Allow the forward reference while
-- guarding both ends, so the same ID can never belong to another business.
DROP TRIGGER tenant_business_default_price_insert;
CREATE TRIGGER tenant_business_default_price_insert BEFORE INSERT ON businesses
WHEN NEW.default_price_list_id IS NOT NULL AND EXISTS (
  SELECT 1 FROM price_lists p WHERE p.id=NEW.default_price_list_id AND p.business_id<>NEW.id
)
BEGIN SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID'); END;

CREATE TRIGGER tenant_price_default_owner_insert BEFORE INSERT ON price_lists
WHEN EXISTS (SELECT 1 FROM businesses b WHERE b.default_price_list_id=NEW.id AND b.id<>NEW.business_id)
BEGIN SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID'); END;
CREATE TRIGGER tenant_price_default_owner_update BEFORE UPDATE OF id,business_id ON price_lists
WHEN EXISTS (SELECT 1 FROM businesses b WHERE b.default_price_list_id=NEW.id AND b.id<>NEW.business_id)
BEGIN SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID'); END;
