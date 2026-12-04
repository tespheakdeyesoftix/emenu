-- A token is allocated on the first lookup. Bulk edits only clear it once.
ALTER TABLE branches ADD COLUMN table_options_token TEXT;
ALTER TABLE businesses ADD COLUMN booking_branches_token TEXT;

CREATE INDEX booking_active_arrivals ON bookings(business_id,branch_id,arrival_at)
  WHERE status IN ('requested','confirmed','checked_in');

CREATE TRIGGER restaurant_tables_options_insert AFTER INSERT ON restaurant_tables
BEGIN
  UPDATE branches SET table_options_token=NULL WHERE id=NEW.branch_id AND table_options_token IS NOT NULL;
END;
CREATE TRIGGER restaurant_tables_options_update AFTER UPDATE OF id,business_id,branch_id,group_id,code,label,sort_order,is_active ON restaurant_tables
WHEN OLD.id IS NOT NEW.id
  OR OLD.business_id IS NOT NEW.business_id
  OR OLD.branch_id IS NOT NEW.branch_id
  OR OLD.group_id IS NOT NEW.group_id
  OR OLD.code IS NOT NEW.code
  OR OLD.label IS NOT NEW.label
  OR OLD.sort_order IS NOT NEW.sort_order
  OR OLD.is_active IS NOT NEW.is_active
BEGIN
  UPDATE branches SET table_options_token=NULL WHERE id IN (OLD.branch_id,NEW.branch_id) AND table_options_token IS NOT NULL;
END;
CREATE TRIGGER restaurant_tables_options_delete AFTER DELETE ON restaurant_tables
BEGIN
  UPDATE branches SET table_options_token=NULL WHERE id=OLD.branch_id AND table_options_token IS NOT NULL;
END;

CREATE TRIGGER table_groups_options_insert AFTER INSERT ON table_groups
BEGIN
  UPDATE branches SET table_options_token=NULL WHERE id=NEW.branch_id AND table_options_token IS NOT NULL;
END;
CREATE TRIGGER table_groups_options_update AFTER UPDATE OF id,business_id,branch_id,name,sort_order,is_active,table_layout_config ON table_groups
WHEN OLD.id IS NOT NEW.id
  OR OLD.business_id IS NOT NEW.business_id
  OR OLD.branch_id IS NOT NEW.branch_id
  OR OLD.name IS NOT NEW.name
  OR OLD.sort_order IS NOT NEW.sort_order
  OR OLD.is_active IS NOT NEW.is_active
  OR OLD.table_layout_config IS NOT NEW.table_layout_config
BEGIN
  UPDATE branches SET table_options_token=NULL WHERE id IN (OLD.branch_id,NEW.branch_id) AND table_options_token IS NOT NULL;
END;
CREATE TRIGGER table_groups_options_delete AFTER DELETE ON table_groups
BEGIN
  UPDATE branches SET table_options_token=NULL WHERE id=OLD.branch_id AND table_options_token IS NOT NULL;
END;

CREATE TRIGGER branches_options_insert AFTER INSERT ON branches
BEGIN
  UPDATE businesses SET booking_branches_token=NULL WHERE id=NEW.business_id AND booking_branches_token IS NOT NULL;
END;
CREATE TRIGGER branches_options_update AFTER UPDATE OF id,business_id,name,slug,is_default,is_active ON branches
WHEN OLD.id IS NOT NEW.id
  OR OLD.business_id IS NOT NEW.business_id
  OR OLD.name IS NOT NEW.name
  OR OLD.slug IS NOT NEW.slug
  OR OLD.is_default IS NOT NEW.is_default
  OR OLD.is_active IS NOT NEW.is_active
BEGIN
  UPDATE businesses SET booking_branches_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND booking_branches_token IS NOT NULL;
END;
CREATE TRIGGER branches_options_delete AFTER DELETE ON branches
BEGIN
  UPDATE businesses SET booking_branches_token=NULL WHERE id=OLD.business_id AND booking_branches_token IS NOT NULL;
END;

CREATE TRIGGER branch_booking_settings_options_insert AFTER INSERT ON branch_booking_settings
BEGIN
  UPDATE businesses SET booking_branches_token=NULL WHERE id=NEW.business_id AND booking_branches_token IS NOT NULL;
END;
CREATE TRIGGER branch_booking_settings_options_update AFTER UPDATE OF business_id,branch_id,enabled ON branch_booking_settings
WHEN OLD.business_id IS NOT NEW.business_id
  OR OLD.branch_id IS NOT NEW.branch_id
  OR OLD.enabled IS NOT NEW.enabled
BEGIN
  UPDATE businesses SET booking_branches_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND booking_branches_token IS NOT NULL;
END;
CREATE TRIGGER branch_booking_settings_options_delete AFTER DELETE ON branch_booking_settings
BEGIN
  UPDATE businesses SET booking_branches_token=NULL WHERE id=OLD.business_id AND booking_branches_token IS NOT NULL;
END;

