-- A NULL token means no reusable report exists. Only the first change after
-- a report read clears the token, including during multi-line checkouts and imports.
ALTER TABLE businesses ADD COLUMN sale_report_token TEXT;
ALTER TABLE businesses ADD COLUMN sale_report_history_token TEXT;
ALTER TABLE businesses ADD COLUMN sale_report_history_through TEXT;

-- Eligible historical reports only depend on sales up to the greatest requested
-- end date. Backdated edits and moves between dates invalidate that generation.

CREATE TRIGGER report_business_settings AFTER UPDATE OF currency,timezone,selling_settings_json ON businesses
WHEN (NEW.sale_report_token IS NOT NULL OR NEW.sale_report_history_token IS NOT NULL)
  AND (OLD.currency IS NOT NEW.currency OR OLD.timezone IS NOT NEW.timezone
  OR OLD.selling_settings_json IS NOT NEW.selling_settings_json) BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.id;
END;
CREATE TRIGGER report_customer_directory AFTER UPDATE OF customer_directory_version ON businesses
WHEN NEW.sale_report_token IS NOT NULL AND OLD.customer_directory_version IS NOT NEW.customer_directory_version BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=NEW.id;
END;

CREATE TRIGGER report_sales_insert AFTER INSERT ON sales BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN NEW.business_date<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  WHERE id=NEW.business_id
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND NEW.business_date<=sale_report_history_through));
END;
CREATE TRIGGER report_sales_update AFTER UPDATE ON sales BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN min(OLD.business_date,NEW.business_date)<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  WHERE id IN (OLD.business_id,NEW.business_id)
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND min(OLD.business_date,NEW.business_date)<=sale_report_history_through));
END;
CREATE TRIGGER report_sales_delete AFTER DELETE ON sales BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN OLD.business_date<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  WHERE id=OLD.business_id
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND OLD.business_date<=sale_report_history_through));
END;

CREATE TRIGGER report_cashier_shifts_insert AFTER INSERT ON cashier_shifts BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=NEW.business_id AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_cashier_shifts_update AFTER UPDATE ON cashier_shifts BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_cashier_shifts_delete AFTER DELETE ON cashier_shifts BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=OLD.business_id AND sale_report_token IS NOT NULL;
END;

CREATE TRIGGER report_working_days_insert AFTER INSERT ON working_days BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=NEW.business_id AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_working_days_update AFTER UPDATE ON working_days BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_working_days_delete AFTER DELETE ON working_days BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=OLD.business_id AND sale_report_token IS NOT NULL;
END;

CREATE TRIGGER report_branches_insert AFTER INSERT ON branches BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_branches_update AFTER UPDATE OF business_id,id,name ON branches BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_branches_delete AFTER DELETE ON branches BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_pos_profiles_insert AFTER INSERT ON pos_profiles BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_pos_profiles_update AFTER UPDATE ON pos_profiles BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_pos_profiles_delete AFTER DELETE ON pos_profiles BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_restaurant_tables_insert AFTER INSERT ON restaurant_tables BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_restaurant_tables_update AFTER UPDATE ON restaurant_tables BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_restaurant_tables_delete AFTER DELETE ON restaurant_tables BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_table_groups_insert AFTER INSERT ON table_groups BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_table_groups_update AFTER UPDATE ON table_groups BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_table_groups_delete AFTER DELETE ON table_groups BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_pos_payment_types_insert AFTER INSERT ON pos_payment_types BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=NEW.business_id AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_pos_payment_types_update AFTER UPDATE ON pos_payment_types BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_pos_payment_types_delete AFTER DELETE ON pos_payment_types BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=OLD.business_id AND sale_report_token IS NOT NULL;
END;

CREATE TRIGGER report_memberships_insert AFTER INSERT ON memberships BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_memberships_update AFTER UPDATE OF business_id,user_id ON memberships BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_memberships_delete AFTER DELETE ON memberships BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_products_insert AFTER INSERT ON products BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_products_update AFTER UPDATE OF business_id,id,category_id,is_available,name,name_km,revenue_group,portions_json ON products BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_products_delete AFTER DELETE ON products BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_categories_insert AFTER INSERT ON categories BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_categories_update AFTER UPDATE OF business_id,id,parent_id,is_active ON categories BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_categories_delete AFTER DELETE ON categories BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_menus_insert AFTER INSERT ON menus BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_menus_update AFTER UPDATE OF business_id,id,parent_id,is_active,deleted_in_admin ON menus BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_menus_delete AFTER DELETE ON menus BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_menu_products_insert AFTER INSERT ON menu_products BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_menu_products_update AFTER UPDATE OF business_id,menu_id,product_id ON menu_products BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_menu_products_delete AFTER DELETE ON menu_products BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_menu_product_exclusions_insert AFTER INSERT ON menu_product_exclusions BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=NEW.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_menu_product_exclusions_update AFTER UPDATE ON menu_product_exclusions BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_menu_product_exclusions_delete AFTER DELETE ON menu_product_exclusions BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE id=OLD.business_id AND (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;

CREATE TRIGGER report_sale_products_insert AFTER INSERT ON sale_products BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN changed.business_date<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  FROM sales AS changed
  WHERE changed.id=NEW.sale_id AND businesses.id=changed.business_id
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND changed.business_date<=sale_report_history_through));
END;
CREATE TRIGGER report_sale_products_update AFTER UPDATE ON sale_products BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN changed.earliest<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  FROM (SELECT business_id,min(business_date) AS earliest FROM sales
        WHERE id IN (OLD.sale_id,NEW.sale_id) GROUP BY business_id) AS changed
  WHERE businesses.id=changed.business_id
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND changed.earliest<=sale_report_history_through));
END;
CREATE TRIGGER report_sale_products_delete AFTER DELETE ON sale_products BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN changed.business_date<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  FROM sales AS changed
  WHERE changed.id=OLD.sale_id AND businesses.id=changed.business_id
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND changed.business_date<=sale_report_history_through));
END;

CREATE TRIGGER report_sale_payments_insert AFTER INSERT ON sale_payments BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN changed.business_date<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  FROM sales AS changed
  WHERE changed.id=NEW.sale_id AND businesses.id=changed.business_id
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND changed.business_date<=sale_report_history_through));
END;
CREATE TRIGGER report_sale_payments_update AFTER UPDATE ON sale_payments BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN changed.earliest<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  FROM (SELECT business_id,min(business_date) AS earliest FROM sales
        WHERE id IN (OLD.sale_id,NEW.sale_id) GROUP BY business_id) AS changed
  WHERE businesses.id=changed.business_id
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND changed.earliest<=sale_report_history_through));
END;
CREATE TRIGGER report_sale_payments_delete AFTER DELETE ON sale_payments BEGIN
  UPDATE businesses SET sale_report_token=NULL,
    sale_report_history_token=CASE WHEN changed.business_date<=sale_report_history_through THEN NULL ELSE sale_report_history_token END
  FROM sales AS changed
  WHERE changed.id=OLD.sale_id AND businesses.id=changed.business_id
    AND (sale_report_token IS NOT NULL OR (sale_report_history_token IS NOT NULL AND changed.business_date<=sale_report_history_through));
END;

CREATE TRIGGER report_pos_sale_reopens_insert AFTER INSERT ON pos_sale_reopens BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM sales WHERE id=NEW.sale_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_pos_sale_reopens_update AFTER UPDATE ON pos_sale_reopens BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM sales WHERE id IN (OLD.sale_id,NEW.sale_id)) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_pos_sale_reopens_delete AFTER DELETE ON pos_sale_reopens BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM sales WHERE id=OLD.sale_id) AND sale_report_token IS NOT NULL;
END;

CREATE TRIGGER report_cash_floats_insert AFTER INSERT ON cash_floats BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id=NEW.shift_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_cash_floats_update AFTER UPDATE ON cash_floats BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id IN (OLD.shift_id,NEW.shift_id)) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_cash_floats_delete AFTER DELETE ON cash_floats BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id=OLD.shift_id) AND sale_report_token IS NOT NULL;
END;

CREATE TRIGGER report_cashier_shift_closing_counts_insert AFTER INSERT ON cashier_shift_closing_counts BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id=NEW.shift_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_cashier_shift_closing_counts_update AFTER UPDATE ON cashier_shift_closing_counts BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id IN (OLD.shift_id,NEW.shift_id)) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_cashier_shift_closing_counts_delete AFTER DELETE ON cashier_shift_closing_counts BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id=OLD.shift_id) AND sale_report_token IS NOT NULL;
END;

CREATE TRIGGER report_cashier_shift_reopens_insert AFTER INSERT ON cashier_shift_reopens BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id = NEW.shift_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_cashier_shift_reopens_update AFTER UPDATE ON cashier_shift_reopens BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id IN (OLD.shift_id,NEW.shift_id)) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_cashier_shift_reopens_delete AFTER DELETE ON cashier_shift_reopens BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (SELECT business_id FROM cashier_shifts WHERE id = OLD.shift_id) AND sale_report_token IS NOT NULL;
END;

CREATE TRIGGER report_pos_store_recoveries_insert AFTER INSERT ON pos_store_recoveries BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id = NEW.business_id AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_pos_store_recoveries_update AFTER UPDATE ON pos_store_recoveries BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_pos_store_recoveries_delete AFTER DELETE ON pos_store_recoveries BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id = OLD.business_id AND sale_report_token IS NOT NULL;
END;

-- The Admin sale detail shows the current price list name for each line.
CREATE TRIGGER report_price_list_insert AFTER INSERT ON price_lists BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=NEW.business_id AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_price_list_update AFTER UPDATE OF name,id,business_id ON price_lists BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id IN (OLD.business_id,NEW.business_id) AND sale_report_token IS NOT NULL;
END;
CREATE TRIGGER report_price_list_delete AFTER DELETE ON price_lists BEGIN
  UPDATE businesses SET sale_report_token=NULL WHERE id=OLD.business_id AND sale_report_token IS NOT NULL;
END;

-- Historical shift and dashboard actor names can outlive a membership.
-- A staff rename, removal or recreation can therefore affect another tenant's history.
CREATE TRIGGER report_users_insert AFTER INSERT ON users BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_users_update AFTER UPDATE OF id,display_name ON users WHEN OLD.id IS NOT NEW.id OR OLD.display_name IS NOT NEW.display_name BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
CREATE TRIGGER report_users_delete AFTER DELETE ON users BEGIN
  UPDATE businesses SET sale_report_token=NULL,sale_report_history_token=NULL WHERE (sale_report_token IS NOT NULL OR sale_report_history_token IS NOT NULL);
END;
