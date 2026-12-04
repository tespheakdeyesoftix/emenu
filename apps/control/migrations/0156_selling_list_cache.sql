-- Revisions exist only for views that have been read. The empty branch covers all branches.
CREATE TABLE selling_list_revisions (
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  branch_scope TEXT NOT NULL,
  kind TEXT NOT NULL,
  token TEXT NOT NULL,
  PRIMARY KEY (business_id, branch_scope, kind)
) WITHOUT ROWID;

CREATE INDEX idx_selling_branch_created ON sales(business_id,branch_id,created_at,id);
CREATE INDEX idx_selling_created ON sales(business_id,created_at,id);

-- Keep exact totals for the unfiltered lists people have opened. No historical backfill is required.
CREATE TABLE selling_list_counts (
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  branch_scope TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('sales','pending')),
  total INTEGER NOT NULL,
  PRIMARY KEY (business_id,branch_scope,kind)
) WITHOUT ROWID;

CREATE TRIGGER selling_count_insert AFTER INSERT ON sales BEGIN
  UPDATE selling_list_counts SET total=total+1 WHERE business_id=NEW.business_id AND branch_scope IN ('',NEW.branch_id)
    AND (kind='sales' OR NEW.status IN ('open','submitted','bill_requested'));
END;
CREATE TRIGGER selling_count_delete AFTER DELETE ON sales BEGIN
  UPDATE selling_list_counts SET total=total-1 WHERE business_id=OLD.business_id AND branch_scope IN ('',OLD.branch_id)
    AND (kind='sales' OR OLD.status IN ('open','submitted','bill_requested'));
END;
CREATE TRIGGER selling_count_move AFTER UPDATE OF business_id,branch_id ON sales
WHEN OLD.business_id IS NOT NEW.business_id OR OLD.branch_id IS NOT NEW.branch_id BEGIN
  UPDATE selling_list_counts SET total=total-1 WHERE business_id=OLD.business_id AND branch_scope IN ('',OLD.branch_id)
    AND (kind='sales' OR OLD.status IN ('open','submitted','bill_requested'));
  UPDATE selling_list_counts SET total=total+1 WHERE business_id=NEW.business_id AND branch_scope IN ('',NEW.branch_id)
    AND (kind='sales' OR NEW.status IN ('open','submitted','bill_requested'));
END;
CREATE TRIGGER selling_count_status AFTER UPDATE OF status ON sales
WHEN OLD.business_id=NEW.business_id AND OLD.branch_id=NEW.branch_id
  AND (OLD.status IN ('open','submitted','bill_requested'))<>(NEW.status IN ('open','submitted','bill_requested')) BEGIN
  UPDATE selling_list_counts SET total=total+CASE WHEN NEW.status IN ('open','submitted','bill_requested') THEN 1 ELSE -1 END
    WHERE business_id=NEW.business_id AND branch_scope IN ('',NEW.branch_id) AND kind='pending';
END;
CREATE TRIGGER selling_count_remove_branch AFTER DELETE ON branches BEGIN
  DELETE FROM selling_list_counts WHERE business_id=OLD.business_id AND branch_scope=OLD.id;
END;

CREATE INDEX idx_selling_table_day ON sales(business_id,business_date,branch_id,table_id,currency)
  WHERE status='paid' AND table_id IS NOT NULL;

CREATE TRIGGER selling_list_sale_insert
AFTER INSERT ON sales
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id=NEW.business_id AND branch_scope IN ('',NEW.branch_id)
    AND (kind='sales' OR (kind='pending' AND NEW.status IN ('open','submitted','bill_requested'))
      OR (NEW.table_id IS NOT NULL AND ((kind='plan' AND NEW.status IN ('open','submitted','bill_requested'))
        OR (kind='plan-paid' AND NEW.status='paid'))));
END;

CREATE TRIGGER selling_list_reversal_insert
AFTER INSERT ON sales
WHEN NEW.reverses_sale_id IS NOT NULL
BEGIN
  DELETE FROM selling_list_revisions WHERE kind IN ('sales','pending') AND (business_id,branch_scope) IN
    (SELECT s.business_id,scope.value FROM sales s,json_each(json_array('',s.branch_id)) scope
     WHERE s.id IN (NEW.reverses_sale_id));
END;

CREATE TRIGGER selling_list_payment_insert
AFTER INSERT ON sale_payments
BEGIN
  DELETE FROM selling_list_revisions WHERE (business_id,branch_scope,kind) IN
    (SELECT s.business_id,scope.value,view.value FROM sales s,json_each(json_array('',s.branch_id)) scope,
      json_each(CASE WHEN s.status IN ('open','submitted','bill_requested') AND s.table_id IS NOT NULL THEN '["sales","pending","plan"]'
        WHEN s.status IN ('open','submitted','bill_requested') THEN '["sales","pending"]' ELSE '["sales"]' END) view
     WHERE s.id IN (NEW.sale_id));
END;

CREATE TRIGGER selling_list_line_insert
AFTER INSERT ON sale_products
BEGIN
  DELETE FROM selling_list_revisions WHERE (business_id,branch_scope,kind) IN
    (SELECT s.business_id,scope.value,view.value FROM sales s,json_each(json_array('',s.branch_id)) scope,
      json_each('["plan"]') view
     WHERE s.id IN (NEW.sale_id) AND s.table_id IS NOT NULL AND s.status IN ('open','submitted','bill_requested'));
END;

CREATE TRIGGER selling_list_sale_update
AFTER UPDATE ON sales
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id=OLD.business_id AND branch_scope IN ('',OLD.branch_id)
    AND (kind='sales' OR (kind='pending' AND OLD.status IN ('open','submitted','bill_requested'))
      OR (OLD.table_id IS NOT NULL AND ((kind='plan' AND OLD.status IN ('open','submitted','bill_requested'))
        OR (kind='plan-paid' AND OLD.status='paid'))));
  DELETE FROM selling_list_revisions WHERE business_id=NEW.business_id AND branch_scope IN ('',NEW.branch_id)
    AND (kind='sales' OR (kind='pending' AND NEW.status IN ('open','submitted','bill_requested'))
      OR (NEW.table_id IS NOT NULL AND ((kind='plan' AND NEW.status IN ('open','submitted','bill_requested'))
        OR (kind='plan-paid' AND NEW.status='paid'))));
END;

CREATE TRIGGER selling_list_reversal_update
AFTER UPDATE OF id,business_id,branch_id,reverses_sale_id ON sales
WHEN OLD.reverses_sale_id IS NOT NULL OR NEW.reverses_sale_id IS NOT NULL
BEGIN
  DELETE FROM selling_list_revisions WHERE kind IN ('sales','pending') AND (business_id,branch_scope) IN
    (SELECT s.business_id,scope.value FROM sales s,json_each(json_array('',s.branch_id)) scope
     WHERE s.id IN (OLD.reverses_sale_id,NEW.reverses_sale_id));
END;

CREATE TRIGGER selling_list_payment_update
AFTER UPDATE ON sale_payments
BEGIN
  DELETE FROM selling_list_revisions WHERE (business_id,branch_scope,kind) IN
    (SELECT s.business_id,scope.value,view.value FROM sales s,json_each(json_array('',s.branch_id)) scope,
      json_each(CASE WHEN s.status IN ('open','submitted','bill_requested') AND s.table_id IS NOT NULL THEN '["sales","pending","plan"]'
        WHEN s.status IN ('open','submitted','bill_requested') THEN '["sales","pending"]' ELSE '["sales"]' END) view
     WHERE s.id IN (OLD.sale_id,NEW.sale_id));
END;

CREATE TRIGGER selling_list_line_update
AFTER UPDATE ON sale_products
BEGIN
  DELETE FROM selling_list_revisions WHERE (business_id,branch_scope,kind) IN
    (SELECT s.business_id,scope.value,view.value FROM sales s,json_each(json_array('',s.branch_id)) scope,
      json_each('["plan"]') view
     WHERE s.id IN (OLD.sale_id,NEW.sale_id) AND s.table_id IS NOT NULL AND s.status IN ('open','submitted','bill_requested'));
END;

CREATE TRIGGER selling_list_sale_delete
AFTER DELETE ON sales
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id=OLD.business_id AND branch_scope IN ('',OLD.branch_id)
    AND (kind='sales' OR (kind='pending' AND OLD.status IN ('open','submitted','bill_requested'))
      OR (OLD.table_id IS NOT NULL AND ((kind='plan' AND OLD.status IN ('open','submitted','bill_requested'))
        OR (kind='plan-paid' AND OLD.status='paid'))));
END;

CREATE TRIGGER selling_list_reversal_delete
AFTER DELETE ON sales
WHEN OLD.reverses_sale_id IS NOT NULL
BEGIN
  DELETE FROM selling_list_revisions WHERE kind IN ('sales','pending') AND (business_id,branch_scope) IN
    (SELECT s.business_id,scope.value FROM sales s,json_each(json_array('',s.branch_id)) scope
     WHERE s.id IN (OLD.reverses_sale_id));
END;

CREATE TRIGGER selling_list_payment_delete
AFTER DELETE ON sale_payments
BEGIN
  DELETE FROM selling_list_revisions WHERE (business_id,branch_scope,kind) IN
    (SELECT s.business_id,scope.value,view.value FROM sales s,json_each(json_array('',s.branch_id)) scope,
      json_each(CASE WHEN s.status IN ('open','submitted','bill_requested') AND s.table_id IS NOT NULL THEN '["sales","pending","plan"]'
        WHEN s.status IN ('open','submitted','bill_requested') THEN '["sales","pending"]' ELSE '["sales"]' END) view
     WHERE s.id IN (OLD.sale_id));
END;

CREATE TRIGGER selling_list_line_delete
AFTER DELETE ON sale_products
BEGIN
  DELETE FROM selling_list_revisions WHERE (business_id,branch_scope,kind) IN
    (SELECT s.business_id,scope.value,view.value FROM sales s,json_each(json_array('',s.branch_id)) scope,
      json_each('["plan"]') view
     WHERE s.id IN (OLD.sale_id) AND s.table_id IS NOT NULL AND s.status IN ('open','submitted','bill_requested'));
END;

CREATE TRIGGER selling_list_branches_insert
AFTER INSERT ON branches
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (NEW.business_id) AND branch_scope IN ('',NEW.id) AND kind IN ('sales','pending','filters');
END;

CREATE TRIGGER selling_list_branches_update
AFTER UPDATE OF id,business_id,name ON branches
WHEN OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id OR OLD.name IS NOT NEW.name
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND branch_scope IN ('',OLD.id,NEW.id) AND kind IN ('sales','pending','filters');
END;

CREATE TRIGGER selling_list_branches_delete
AFTER DELETE ON branches
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND branch_scope IN ('',OLD.id) AND kind IN ('sales','pending','filters');
END;

CREATE TRIGGER selling_list_pos_profiles_insert
AFTER INSERT ON pos_profiles
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (NEW.business_id) AND branch_scope IN ('',NEW.branch_id) AND kind IN ('sales','pending','plan','filters');
END;

CREATE TRIGGER selling_list_pos_profiles_update
AFTER UPDATE OF id,business_id,branch_id,name ON pos_profiles
WHEN OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id OR OLD.branch_id IS NOT NEW.branch_id OR OLD.name IS NOT NEW.name
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND branch_scope IN ('',OLD.branch_id,NEW.branch_id) AND kind IN ('sales','pending','plan','filters');
END;

CREATE TRIGGER selling_list_pos_profiles_delete
AFTER DELETE ON pos_profiles
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND branch_scope IN ('',OLD.branch_id) AND kind IN ('sales','pending','plan','filters');
END;

CREATE TRIGGER selling_list_working_days_insert
AFTER INSERT ON working_days
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (NEW.business_id) AND branch_scope IN ('',NEW.branch_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_working_days_update
AFTER UPDATE OF id,business_id,branch_id,document_number ON working_days
WHEN OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id OR OLD.branch_id IS NOT NEW.branch_id OR OLD.document_number IS NOT NEW.document_number
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND branch_scope IN ('',OLD.branch_id,NEW.branch_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_working_days_delete
AFTER DELETE ON working_days
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND branch_scope IN ('',OLD.branch_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_cashier_shifts_insert
AFTER INSERT ON cashier_shifts
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (NEW.business_id) AND branch_scope IN ('',NEW.branch_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_cashier_shifts_update
AFTER UPDATE OF id,business_id,branch_id,document_number ON cashier_shifts
WHEN OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id OR OLD.branch_id IS NOT NEW.branch_id OR OLD.document_number IS NOT NEW.document_number
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND branch_scope IN ('',OLD.branch_id,NEW.branch_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_cashier_shifts_delete
AFTER DELETE ON cashier_shifts
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND branch_scope IN ('',OLD.branch_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_memberships_insert
AFTER INSERT ON memberships
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (NEW.business_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_memberships_update
AFTER UPDATE OF business_id,user_id ON memberships
WHEN OLD.business_id IS NOT NEW.business_id OR OLD.user_id IS NOT NEW.user_id
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_memberships_delete
AFTER DELETE ON memberships
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND kind IN ('sales','pending');
END;

CREATE TRIGGER selling_list_pos_customers_insert
AFTER INSERT ON pos_customers
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (NEW.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_pos_customers_update
AFTER UPDATE OF id,business_id,name ON pos_customers
WHEN OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id OR OLD.name IS NOT NEW.name
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_pos_customers_delete
AFTER DELETE ON pos_customers
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_restaurant_tables_insert
AFTER INSERT ON restaurant_tables
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (NEW.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_restaurant_tables_update
AFTER UPDATE OF id,branch_id,business_id,code,label ON restaurant_tables
WHEN OLD.id IS NOT NEW.id OR OLD.branch_id IS NOT NEW.branch_id OR OLD.business_id IS NOT NEW.business_id OR OLD.code IS NOT NEW.code OR OLD.label IS NOT NEW.label
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_restaurant_tables_delete
AFTER DELETE ON restaurant_tables
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_pos_payment_types_insert
AFTER INSERT ON pos_payment_types
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (NEW.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_pos_payment_types_update
AFTER UPDATE OF id,business_id,name,currency ON pos_payment_types
WHEN OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id OR OLD.name IS NOT NEW.name OR OLD.currency IS NOT NEW.currency
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_pos_payment_types_delete
AFTER DELETE ON pos_payment_types
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND kind IN ('filters');
END;

CREATE TRIGGER selling_list_settings
AFTER UPDATE OF selling_settings_json ON businesses
WHEN OLD.selling_settings_json IS NOT NEW.selling_settings_json
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id=NEW.id AND kind IN ('sales','pending','filters');
END;

CREATE TRIGGER selling_list_user_insert
AFTER INSERT ON users
BEGIN
  DELETE FROM selling_list_revisions WHERE kind IN ('sales','pending') AND business_id IN
    (SELECT business_id FROM memberships WHERE user_id IN (NEW.id));
END;

CREATE TRIGGER selling_list_user_update
AFTER UPDATE OF id,display_name ON users
WHEN OLD.id IS NOT NEW.id OR OLD.display_name IS NOT NEW.display_name
BEGIN
  DELETE FROM selling_list_revisions WHERE kind IN ('sales','pending') AND business_id IN
    (SELECT business_id FROM memberships WHERE user_id IN (OLD.id,NEW.id));
END;

CREATE TRIGGER selling_list_user_delete
AFTER DELETE ON users
BEGIN
  DELETE FROM selling_list_revisions WHERE kind IN ('sales','pending') AND business_id IN
    (SELECT business_id FROM memberships WHERE user_id IN (OLD.id));
END;

-- Filter options also include historical references that have no current directory entry.

CREATE TRIGGER selling_list_historical_options_insert
AFTER INSERT ON sales
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id=NEW.business_id AND branch_scope='' AND kind='filters'
    AND (NOT EXISTS (SELECT 1 FROM pos_customers WHERE business_id=NEW.business_id AND id=NEW.customer_id)
      OR (NEW.table_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM restaurant_tables WHERE business_id=NEW.business_id AND id=NEW.table_id)));
END;

CREATE TRIGGER selling_list_tender_options_insert
AFTER INSERT ON sale_payments
BEGIN
  DELETE FROM selling_list_revisions WHERE branch_scope='' AND kind='filters' AND NEW.entry_type<>'change'
    AND business_id=(SELECT business_id FROM sales WHERE id=NEW.sale_id)
    AND NOT EXISTS (SELECT 1 FROM pos_payment_types p WHERE p.business_id=selling_list_revisions.business_id AND p.id=NEW.payment_type_id);
END;

CREATE TRIGGER selling_list_historical_options_update
AFTER UPDATE OF id,business_id,branch_id,created_at,customer_id,customer_name,table_id,table_code,table_label ON sales
WHEN OLD.id IS NOT NEW.id OR OLD.business_id IS NOT NEW.business_id OR OLD.branch_id IS NOT NEW.branch_id OR OLD.created_at IS NOT NEW.created_at OR OLD.customer_id IS NOT NEW.customer_id OR OLD.customer_name IS NOT NEW.customer_name OR OLD.table_id IS NOT NEW.table_id OR OLD.table_code IS NOT NEW.table_code OR OLD.table_label IS NOT NEW.table_label
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id=OLD.business_id AND branch_scope='' AND kind='filters'
    AND (NOT EXISTS (SELECT 1 FROM pos_customers WHERE business_id=OLD.business_id AND id=OLD.customer_id)
      OR (OLD.table_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM restaurant_tables WHERE business_id=OLD.business_id AND id=OLD.table_id)));
  DELETE FROM selling_list_revisions WHERE business_id=NEW.business_id AND branch_scope='' AND kind='filters'
    AND (NOT EXISTS (SELECT 1 FROM pos_customers WHERE business_id=NEW.business_id AND id=NEW.customer_id)
      OR (NEW.table_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM restaurant_tables WHERE business_id=NEW.business_id AND id=NEW.table_id)));
END;

CREATE TRIGGER selling_list_tender_options_update
AFTER UPDATE ON sale_payments
BEGIN
  DELETE FROM selling_list_revisions WHERE branch_scope='' AND kind='filters' AND OLD.entry_type<>'change'
    AND business_id=(SELECT business_id FROM sales WHERE id=OLD.sale_id)
    AND NOT EXISTS (SELECT 1 FROM pos_payment_types p WHERE p.business_id=selling_list_revisions.business_id AND p.id=OLD.payment_type_id);
  DELETE FROM selling_list_revisions WHERE branch_scope='' AND kind='filters' AND NEW.entry_type<>'change'
    AND business_id=(SELECT business_id FROM sales WHERE id=NEW.sale_id)
    AND NOT EXISTS (SELECT 1 FROM pos_payment_types p WHERE p.business_id=selling_list_revisions.business_id AND p.id=NEW.payment_type_id);
END;

CREATE TRIGGER selling_list_historical_options_delete
AFTER DELETE ON sales
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id=OLD.business_id AND branch_scope='' AND kind='filters'
    AND (NOT EXISTS (SELECT 1 FROM pos_customers WHERE business_id=OLD.business_id AND id=OLD.customer_id)
      OR (OLD.table_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM restaurant_tables WHERE business_id=OLD.business_id AND id=OLD.table_id)));
END;

CREATE TRIGGER selling_list_tender_options_delete
AFTER DELETE ON sale_payments
BEGIN
  DELETE FROM selling_list_revisions WHERE branch_scope='' AND kind='filters' AND OLD.entry_type<>'change'
    AND business_id=(SELECT business_id FROM sales WHERE id=OLD.sale_id)
    AND NOT EXISTS (SELECT 1 FROM pos_payment_types p WHERE p.business_id=selling_list_revisions.business_id AND p.id=OLD.payment_type_id);
END;

CREATE TRIGGER selling_list_historical_payment_update
BEFORE UPDATE OF business_id,id,settled_at,created_at ON sales
WHEN OLD.business_id IS NOT NEW.business_id OR OLD.id IS NOT NEW.id OR OLD.settled_at IS NOT NEW.settled_at OR OLD.created_at IS NOT NEW.created_at
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id,NEW.business_id) AND branch_scope='' AND kind='filters'
    AND EXISTS (SELECT 1 FROM active_sale_payments p WHERE p.sale_id=OLD.id AND p.entry_type<>'change'
      AND NOT EXISTS (SELECT 1 FROM pos_payment_types t WHERE t.business_id=selling_list_revisions.business_id AND t.id=p.payment_type_id));
END;

CREATE TRIGGER selling_list_historical_payment_delete
BEFORE DELETE ON sales
BEGIN
  DELETE FROM selling_list_revisions WHERE business_id IN (OLD.business_id) AND branch_scope='' AND kind='filters'
    AND EXISTS (SELECT 1 FROM active_sale_payments p WHERE p.sale_id=OLD.id AND p.entry_type<>'change'
      AND NOT EXISTS (SELECT 1 FROM pos_payment_types t WHERE t.business_id=selling_list_revisions.business_id AND t.id=p.payment_type_id));
END;
