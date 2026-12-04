-- Let an authenticated register revalidate its order list with one primary-key read.
ALTER TABLE businesses ADD COLUMN online_orders_version INTEGER NOT NULL DEFAULT 1;
CREATE TRIGGER online_orders_insert AFTER INSERT ON orders BEGIN
  UPDATE businesses SET online_orders_version=online_orders_version+1 WHERE id=NEW.business_id;
END;
CREATE TRIGGER online_orders_delete AFTER DELETE ON orders BEGIN
  UPDATE businesses SET online_orders_version=online_orders_version+1 WHERE id=OLD.business_id;
END;
CREATE TRIGGER online_orders_update AFTER UPDATE ON orders BEGIN
  UPDATE businesses SET online_orders_version=online_orders_version+1 WHERE id IN (OLD.business_id,NEW.business_id);
END;
-- Order summaries display the current table, group and branch labels.
CREATE TRIGGER online_orders_table_update AFTER UPDATE OF code,label,group_id,id,business_id ON restaurant_tables
WHEN OLD.code IS NOT NEW.code OR OLD.label IS NOT NEW.label OR OLD.group_id IS NOT NEW.group_id
  OR OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id BEGIN
  UPDATE businesses SET online_orders_version=online_orders_version+1 WHERE id IN (OLD.business_id,NEW.business_id);
END;
CREATE TRIGGER online_orders_group_update AFTER UPDATE OF name,id,business_id ON table_groups
WHEN OLD.name IS NOT NEW.name OR OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id BEGIN
  UPDATE businesses SET online_orders_version=online_orders_version+1 WHERE id IN (OLD.business_id,NEW.business_id);
END;
CREATE TRIGGER online_orders_branch_update AFTER UPDATE OF name,slug,id,business_id ON branches
WHEN OLD.name IS NOT NEW.name OR OLD.slug IS NOT NEW.slug OR OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id BEGIN
  UPDATE businesses SET online_orders_version=online_orders_version+1 WHERE id IN (OLD.business_id,NEW.business_id);
END;

CREATE INDEX idx_orders_branch_status_date ON orders(business_id,branch_id,status,posting_date);
CREATE INDEX idx_register_catalog_order ON products(business_id,sort_order,id) WHERE is_available=1;
CREATE INDEX idx_register_customer_order ON pos_customers(business_id,is_walk_in DESC,name COLLATE NOCASE,id);
CREATE INDEX idx_analytics_retention ON analytics_events(created_at);
CREATE INDEX idx_telegram_order_retention ON telegram_order_deliveries(updated_at);
CREATE INDEX idx_pos_login_limit_expiry ON pos_login_limits(window_start);

CREATE INDEX idx_register_pending_sales ON sales(business_id,profile_id)
  WHERE origin='pos' AND status IN ('open','submitted','bill_requested');
CREATE INDEX idx_register_cancelled_sales ON sales(business_id,profile_id,julianday(updated_at))
  WHERE origin='pos' AND status='cancelled';
CREATE INDEX idx_register_paid_working_day ON sales(working_day_id,business_id,profile_id)
  WHERE origin='pos' AND status='paid' AND working_day_id IS NOT NULL;
