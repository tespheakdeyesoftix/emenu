-- Keep sidebar counts and list order indexed, so opening a ten-row page does
-- not scan and sort every table in the business.
ALTER TABLE table_groups ADD COLUMN table_count INTEGER NOT NULL DEFAULT 0 CHECK(table_count>=0);
ALTER TABLE table_groups ADD COLUMN active_table_count INTEGER NOT NULL DEFAULT 0 CHECK(active_table_count>=0);
ALTER TABLE restaurant_tables ADD COLUMN group_sort_order INTEGER NOT NULL DEFAULT 0;

UPDATE table_groups SET
  table_count=(SELECT COUNT(*) FROM restaurant_tables t WHERE t.business_id=table_groups.business_id AND t.group_id=table_groups.id),
  active_table_count=(SELECT COUNT(*) FROM restaurant_tables t WHERE t.business_id=table_groups.business_id AND t.group_id=table_groups.id AND t.is_active=1);
UPDATE restaurant_tables SET group_sort_order=COALESCE((SELECT sort_order FROM table_groups g WHERE g.business_id=restaurant_tables.business_id AND g.id=restaurant_tables.group_id),0);

CREATE INDEX idx_tables_management_page ON restaurant_tables(business_id,group_sort_order,sort_order,code,id);
CREATE INDEX idx_tables_management_branch_page ON restaurant_tables(business_id,branch_id,group_sort_order,sort_order,code,id);
CREATE INDEX idx_tables_management_group_page ON restaurant_tables(business_id,group_id,sort_order,code,id);

CREATE TRIGGER table_management_insert AFTER INSERT ON restaurant_tables BEGIN
  UPDATE table_groups SET table_count=table_count+1,active_table_count=active_table_count+CASE WHEN NEW.is_active=1 THEN 1 ELSE 0 END
    WHERE business_id=NEW.business_id AND id=NEW.group_id;
  UPDATE restaurant_tables SET group_sort_order=COALESCE((SELECT sort_order FROM table_groups WHERE business_id=NEW.business_id AND id=NEW.group_id),0)
    WHERE business_id=NEW.business_id AND id=NEW.id;
END;
CREATE TRIGGER table_management_update AFTER UPDATE OF group_id,business_id,is_active ON restaurant_tables
WHEN OLD.group_id IS NOT NEW.group_id OR OLD.business_id IS NOT NEW.business_id OR OLD.is_active IS NOT NEW.is_active BEGIN
  UPDATE table_groups SET table_count=table_count-1,active_table_count=active_table_count-CASE WHEN OLD.is_active=1 THEN 1 ELSE 0 END
    WHERE business_id=OLD.business_id AND id=OLD.group_id;
  UPDATE table_groups SET table_count=table_count+1,active_table_count=active_table_count+CASE WHEN NEW.is_active=1 THEN 1 ELSE 0 END
    WHERE business_id=NEW.business_id AND id=NEW.group_id;
  UPDATE restaurant_tables SET group_sort_order=COALESCE((SELECT sort_order FROM table_groups WHERE business_id=NEW.business_id AND id=NEW.group_id),0)
    WHERE business_id=NEW.business_id AND id=NEW.id;
END;
CREATE TRIGGER table_management_delete AFTER DELETE ON restaurant_tables BEGIN
  UPDATE table_groups SET table_count=table_count-1,active_table_count=active_table_count-CASE WHEN OLD.is_active=1 THEN 1 ELSE 0 END
    WHERE business_id=OLD.business_id AND id=OLD.group_id;
END;
CREATE TRIGGER table_management_group_order AFTER UPDATE OF sort_order ON table_groups
WHEN OLD.sort_order IS NOT NEW.sort_order BEGIN
  UPDATE restaurant_tables SET group_sort_order=NEW.sort_order WHERE business_id=NEW.business_id AND group_id=NEW.id;
END;
