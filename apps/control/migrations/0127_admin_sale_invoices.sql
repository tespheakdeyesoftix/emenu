-- Backend invoices have a required branch and optional register/operating periods.

-- Preserve every dependent record and its rowid while removing the register NOT NULL constraint.

PRAGMA defer_foreign_keys=ON;

CREATE TABLE __admin_backup_sales AS SELECT rowid AS __source_rowid,* FROM sales;

CREATE TABLE __admin_backup_sale_products AS SELECT rowid AS __source_rowid,* FROM sale_products;

CREATE TABLE __admin_backup_sale_payments AS SELECT rowid AS __source_rowid,* FROM sale_payments;

CREATE TABLE __admin_backup_pos_bill_splits AS SELECT rowid AS __source_rowid,* FROM pos_bill_splits;

CREATE TABLE __admin_backup_pos_sale_reopens AS SELECT rowid AS __source_rowid,* FROM pos_sale_reopens;

CREATE TABLE __admin_backup_sale_invoice_shares AS SELECT rowid AS __source_rowid,* FROM sale_invoice_shares;

DROP TRIGGER pos_branch_deactivation_guard;

DROP TRIGGER subscription_pos_daily_sale_import;

DROP TRIGGER subscription_pos_daily_sale_checkout;

DROP TRIGGER pos_sale_product_status_insert;

DROP TRIGGER pos_sale_product_status_update;

DROP TRIGGER pos_table_bill_insert_guard;

DROP TRIGGER pos_table_bill_move_guard;

DROP TRIGGER pos_snapshot_product_category;

DROP TRIGGER pos_replace_product_category;

DROP TRIGGER business_default_document_series;

DROP TRIGGER pos_issue_document;

DROP TRIGGER pos_reserve_document_range;

DROP TRIGGER sale_product_revenue_group_insert;

DROP TRIGGER sale_product_revenue_group_product_change;

DROP TABLE sales;

CREATE TABLE sales (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  profile_id TEXT,
  working_day_id TEXT,
  shift_id TEXT,
  reverses_sale_id TEXT UNIQUE,
  revision INTEGER NOT NULL DEFAULT 1,
  business_date TEXT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('USD','KHR')),
  secondary_exchange_rate TEXT NOT NULL,
  tax_mode TEXT NOT NULL CHECK (tax_mode IN ('disabled','inclusive','exclusive')),
  tax_rate_bps INTEGER NOT NULL,
  subtotal_minor INTEGER NOT NULL,
  tax_minor INTEGER NOT NULL,
  total_minor INTEGER NOT NULL,
  table_id TEXT,
  table_code TEXT,
  table_label TEXT,
  customer_id TEXT NOT NULL,
  customer_name TEXT NOT NULL,
  receipt_json TEXT NOT NULL CHECK (json_valid(receipt_json)),
  note TEXT,
  reason TEXT,
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  updated_by TEXT NOT NULL,
  settled_at TEXT,
  settled_by TEXT, tax_rule_json TEXT CHECK (tax_rule_json IS NULL OR json_valid(tax_rule_json)), discount_minor INTEGER NOT NULL DEFAULT 0, tax_1_amount INTEGER NOT NULL DEFAULT 0, tax_2_amount INTEGER NOT NULL DEFAULT 0, tax_3_amount INTEGER NOT NULL DEFAULT 0, total_tax_amount INTEGER GENERATED ALWAYS AS (tax_1_amount + tax_2_amount + tax_3_amount) VIRTUAL, total_amount INTEGER GENERATED ALWAYS AS (subtotal_minor - discount_minor + total_tax_amount) VIRTUAL, guest_cover INTEGER
  CHECK (guest_cover IS NULL OR guest_cover BETWEEN 1 AND 1000), status TEXT NOT NULL DEFAULT 'open'
  CHECK (status IN ('open','submitted','bill_requested','paid','cancelled')), additional_table_bill INTEGER NOT NULL DEFAULT 0
  CHECK (additional_table_bill IN (0, 1)), bill_discount_json TEXT
  CHECK (bill_discount_json IS NULL OR json_valid(bill_discount_json)), tip_minor INTEGER NOT NULL DEFAULT 0 CHECK (
  (reverses_sale_id IS NULL AND tip_minor BETWEEN 0 AND 100000000000)
  OR (reverses_sale_id IS NOT NULL AND tip_minor BETWEEN -100000000000 AND 0)
), split_root_id TEXT, split_rounding_minor INTEGER NOT NULL DEFAULT 0, document_number TEXT, sale_type TEXT NOT NULL DEFAULT 'dine_in'
  CHECK (length(sale_type) BETWEEN 1 AND 40 AND sale_type NOT GLOB '*[^a-z0-9_]*'), delivery_company TEXT, currency_rounding_minor INTEGER NOT NULL DEFAULT 0, currency_rounding_rule TEXT,
  origin TEXT NOT NULL DEFAULT 'pos' CHECK (origin IN ('pos','admin')),
  UNIQUE (business_id,profile_id,id),
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id) ON DELETE CASCADE,
  FOREIGN KEY (shift_id) REFERENCES cashier_shifts(id),
  FOREIGN KEY (business_id,branch_id,profile_id) REFERENCES pos_profiles(business_id,branch_id,id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,branch_id,working_day_id) REFERENCES working_days(business_id,branch_id,id),
  FOREIGN KEY (business_id,profile_id,shift_id) REFERENCES cashier_shifts(business_id,profile_id,id),
  FOREIGN KEY (business_id,profile_id,reverses_sale_id) REFERENCES sales(business_id,profile_id,id)
);

CREATE INDEX idx_pos_sale_history ON sales(business_id,profile_id,business_date,created_at,id);

CREATE INDEX idx_pos_sale_created ON sales(business_id,profile_id,created_at,id);

CREATE INDEX idx_pos_sale_shift ON sales(shift_id) WHERE shift_id IS NOT NULL;

CREATE INDEX idx_pos_open_bill_day ON sales(working_day_id) WHERE status IN ('open','submitted','bill_requested');

CREATE INDEX idx_pos_open_bill_branch ON sales(business_id,branch_id) WHERE status IN ('open','submitted','bill_requested');

CREATE INDEX idx_pos_paid_sales_by_day ON sales(business_id,business_date)
  WHERE status='paid' AND reverses_sale_id IS NULL;

CREATE INDEX idx_pos_open_table_bill ON sales(business_id,profile_id,table_id)
  WHERE table_id IS NOT NULL AND status IN ('open','submitted','bill_requested');

CREATE INDEX idx_pos_sale_type_history ON sales(business_id,sale_type,business_date);

CREATE INDEX sale_document_number ON sales(branch_id,document_number) WHERE document_number IS NOT NULL;

CREATE INDEX idx_sales_delivery_company ON sales(business_id,delivery_company) WHERE delivery_company IS NOT NULL;

CREATE INDEX idx_pos_dashboard_sales ON sales(business_id,business_date,id);

CREATE UNIQUE INDEX idx_sales_business_invoice ON sales(business_id,id);

INSERT INTO sales(rowid,id,business_id,branch_id,profile_id,working_day_id,shift_id,reverses_sale_id,revision,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,table_id,table_code,table_label,customer_id,customer_name,receipt_json,note,reason,created_at,created_by,updated_at,updated_by,settled_at,settled_by,tax_rule_json,discount_minor,tax_1_amount,tax_2_amount,tax_3_amount,guest_cover,status,additional_table_bill,bill_discount_json,tip_minor,split_root_id,split_rounding_minor,document_number,sale_type,delivery_company,currency_rounding_minor,currency_rounding_rule) SELECT __source_rowid,id,business_id,branch_id,profile_id,working_day_id,shift_id,reverses_sale_id,revision,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,table_id,table_code,table_label,customer_id,customer_name,receipt_json,note,reason,created_at,created_by,updated_at,updated_by,settled_at,settled_by,tax_rule_json,discount_minor,tax_1_amount,tax_2_amount,tax_3_amount,guest_cover,status,additional_table_bill,bill_discount_json,tip_minor,split_root_id,split_rounding_minor,document_number,sale_type,delivery_company,currency_rounding_minor,currency_rounding_rule FROM __admin_backup_sales;

INSERT INTO sale_products(rowid,id,sale_id,line_number,product_id,product_code,product_name,portion_id,portion_name,price_list_id,modifiers_json,quantity,unit_price_minor,subtotal_minor,tax_minor,total_minor,note,discount_minor,tax_1_amount,tax_2_amount,tax_3_amount,base_price_override_minor,is_free,status,line_key,order_session,ordered_at,ordered_by,ordered_by_name,void_reason,price_change_reason,free_reason,discount_bps,discount_note,category_id,category_name,allow_discount,revenue_group) SELECT __source_rowid,id,sale_id,line_number,product_id,product_code,product_name,portion_id,portion_name,price_list_id,modifiers_json,quantity,unit_price_minor,subtotal_minor,tax_minor,total_minor,note,discount_minor,tax_1_amount,tax_2_amount,tax_3_amount,base_price_override_minor,is_free,status,line_key,order_session,ordered_at,ordered_by,ordered_by_name,void_reason,price_change_reason,free_reason,discount_bps,discount_note,category_id,category_name,allow_discount,revenue_group FROM __admin_backup_sale_products;

INSERT INTO sale_payments(rowid,id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor,reference,reverses_payment_id,cancelled_at_revision) SELECT __source_rowid,id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor,reference,reverses_payment_id,cancelled_at_revision FROM __admin_backup_sale_payments;

INSERT INTO pos_bill_splits(rowid,root_id,original_json,manifest_json) SELECT __source_rowid,root_id,original_json,manifest_json FROM __admin_backup_pos_bill_splits;

INSERT INTO pos_sale_reopens(rowid,sale_id,paid_revision,reopened_at,reopened_by,reason,paid_snapshot_json) SELECT __source_rowid,sale_id,paid_revision,reopened_at,reopened_by,reason,paid_snapshot_json FROM __admin_backup_pos_sale_reopens;

INSERT INTO sale_invoice_shares(rowid,id,business_id,sale_id,token_hash,format,locale,snapshot_json,created_by,created_at,expires_at,revoked_at) SELECT __source_rowid,id,business_id,sale_id,token_hash,format,locale,snapshot_json,created_by,created_at,expires_at,revoked_at FROM __admin_backup_sale_invoice_shares;

CREATE TRIGGER pos_branch_deactivation_guard BEFORE UPDATE OF is_active ON branches
WHEN OLD.is_active=1 AND NEW.is_active=0 AND (
  EXISTS (SELECT 1 FROM working_days WHERE business_id=OLD.business_id AND branch_id=OLD.id AND closed_at IS NULL)
  OR EXISTS (SELECT 1 FROM cashier_shifts WHERE business_id=OLD.business_id AND branch_id=OLD.id AND closed_at IS NULL)
  OR EXISTS (SELECT 1 FROM sales WHERE business_id=OLD.business_id AND branch_id=OLD.id AND status IN ('open','submitted','bill_requested'))
)
BEGIN
  SELECT RAISE(ABORT,'POS_BRANCH_HAS_ACTIVITY');
END;

CREATE TRIGGER subscription_pos_daily_sale_import BEFORE INSERT ON sales
WHEN NEW.status='paid' AND NEW.reverses_sale_id IS NULL AND EXISTS (
  SELECT 1 FROM business_subscriptions s JOIN subscription_plans p ON p.id=s.plan_id
  WHERE s.business_id=NEW.business_id AND p.max_daily_pos_sales IS NOT NULL
    AND (SELECT COUNT(*) FROM sales
         WHERE business_id=NEW.business_id AND business_date=NEW.business_date
           AND status='paid' AND reverses_sale_id IS NULL)>=p.max_daily_pos_sales
)
BEGIN
  SELECT RAISE(ABORT, 'PLAN_DAILY_POS_SALE_LIMIT');
END;

CREATE TRIGGER subscription_pos_daily_sale_checkout BEFORE UPDATE OF status ON sales
WHEN OLD.status<>'paid' AND NEW.status='paid' AND NEW.reverses_sale_id IS NULL AND EXISTS (
  SELECT 1 FROM business_subscriptions s JOIN subscription_plans p ON p.id=s.plan_id
  WHERE s.business_id=NEW.business_id AND p.max_daily_pos_sales IS NOT NULL
    AND (SELECT COUNT(*) FROM sales
         WHERE business_id=NEW.business_id AND business_date=NEW.business_date
           AND status='paid' AND reverses_sale_id IS NULL)>=p.max_daily_pos_sales
)
BEGIN
  SELECT RAISE(ABORT, 'PLAN_DAILY_POS_SALE_LIMIT');
END;

CREATE TRIGGER pos_sale_product_status_insert AFTER INSERT ON sale_products
WHEN NEW.status='new' AND (SELECT status FROM sales WHERE id=NEW.sale_id)<>'open'
BEGIN
  UPDATE sale_products SET status=CASE (SELECT status FROM sales WHERE id=NEW.sale_id) WHEN 'bill_requested' THEN 'submitted' ELSE (SELECT status FROM sales WHERE id=NEW.sale_id) END WHERE id=NEW.id;
END;

CREATE TRIGGER pos_sale_product_status_update AFTER UPDATE OF status ON sales
WHEN OLD.status<>NEW.status
BEGIN
  UPDATE sale_products SET status=CASE NEW.status WHEN 'open' THEN 'new' WHEN 'bill_requested' THEN 'submitted' ELSE NEW.status END
    WHERE sale_id=NEW.id AND status<>'void';
END;

CREATE TRIGGER pos_table_bill_insert_guard
BEFORE INSERT ON sales
WHEN NEW.table_id IS NOT NULL
  AND NEW.status IN ('open','submitted','bill_requested')
  AND NEW.additional_table_bill = 0
  AND NOT EXISTS (
    SELECT 1 FROM sales WHERE id=NEW.id AND business_id=NEW.business_id
      AND profile_id=NEW.profile_id AND table_id=NEW.table_id
      AND status IN ('open','submitted','bill_requested')
  )
  AND EXISTS (
    SELECT 1 FROM sales WHERE business_id=NEW.business_id AND profile_id=NEW.profile_id
      AND table_id=NEW.table_id AND id<>NEW.id
      AND status IN ('open','submitted','bill_requested')
  )
BEGIN
  SELECT RAISE(ABORT, 'POS_TABLE_OCCUPIED');
END;

CREATE TRIGGER pos_table_bill_move_guard
BEFORE UPDATE OF table_id,status,business_id,profile_id ON sales
WHEN NEW.table_id IS NOT NULL
  AND NEW.status IN ('open','submitted','bill_requested')
  AND NEW.additional_table_bill = 0
  AND (
    OLD.table_id IS NOT NEW.table_id OR OLD.business_id<>NEW.business_id
    OR OLD.profile_id<>NEW.profile_id
    OR OLD.status NOT IN ('open','submitted','bill_requested')
  )
  AND EXISTS (
    SELECT 1 FROM sales WHERE business_id=NEW.business_id AND profile_id=NEW.profile_id
      AND table_id=NEW.table_id AND id<>OLD.id
      AND status IN ('open','submitted','bill_requested')
  )
BEGIN
  SELECT RAISE(ABORT, 'POS_TABLE_OCCUPIED');
END;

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

CREATE TRIGGER business_default_document_series AFTER INSERT ON businesses BEGIN
  INSERT INTO document_series(id,business_id,name,table_name,template,reset,digits) VALUES
    ('ds_'||lower(hex(randomblob(16))),NEW.id,'Working day','working_days','WD-{YYYY}-','yearly',4),
    ('ds_'||lower(hex(randomblob(16))),NEW.id,'Cashier shift','cashier_shifts','SH-','continues',4),
    ('ds_'||lower(hex(randomblob(16))),NEW.id,'Sale','sales','INV-{YYYYMM}-','monthly',6);
END;

CREATE TRIGGER pos_issue_document INSTEAD OF INSERT ON pos_document_requests BEGIN
  SELECT CASE WHEN NOT (
    (NEW.kind='working_day' AND EXISTS(SELECT 1 FROM working_days WHERE id=NEW.resource_id AND branch_id=NEW.branch_id)) OR
    (NEW.kind='cashier_shift' AND EXISTS(SELECT 1 FROM cashier_shifts WHERE id=NEW.resource_id AND branch_id=NEW.branch_id AND profile_id=NEW.profile_id)) OR
    (NEW.kind='sale' AND EXISTS(SELECT 1 FROM sales WHERE id=NEW.resource_id AND branch_id=NEW.branch_id AND profile_id=NEW.profile_id)))
    THEN RAISE(ABORT,'INVALID_DOCUMENT_SERIES') END;
  INSERT INTO pos_range_requests(id,branch_id,profile_id,kind,business_date,size,series_id)
    SELECT 'auto:'||NEW.kind||':'||NEW.resource_id,NEW.branch_id,NEW.profile_id,NEW.kind,NEW.business_date,1,NEW.series_id
    WHERE NEW.range_id IS NULL AND NOT EXISTS(SELECT 1 FROM pos_document_ranges WHERE id='auto:'||NEW.kind||':'||NEW.resource_id)
      AND NOT EXISTS(SELECT 1 FROM working_days WHERE NEW.kind='working_day' AND id=NEW.resource_id AND document_number IS NOT NULL)
      AND NOT EXISTS(SELECT 1 FROM cashier_shifts WHERE NEW.kind='cashier_shift' AND id=NEW.resource_id AND document_number IS NOT NULL)
      AND NOT EXISTS(SELECT 1 FROM sales WHERE NEW.kind='sale' AND id=NEW.resource_id AND document_number IS NOT NULL);
  SELECT CASE WHEN NEW.range_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM pos_document_ranges r WHERE r.id=NEW.range_id AND r.branch_id=NEW.branch_id
      AND r.profile_id=NEW.profile_id AND r.kind=NEW.kind AND NEW.ordinal BETWEEN r.first_value AND r.last_value
      AND r.period=substr(replace(NEW.business_date,'-',''),1,length(r.period))
  ) THEN RAISE(ABORT,'INVALID_DOCUMENT_RANGE') END;
  UPDATE working_days SET document_number=(SELECT r.prefix||printf('%0*d',r.digits,COALESCE(NEW.ordinal,r.first_value))
    FROM pos_document_ranges r WHERE r.id=COALESCE(NEW.range_id,'auto:'||NEW.kind||':'||NEW.resource_id))
    WHERE NEW.kind='working_day' AND id=NEW.resource_id AND document_number IS NULL;
  UPDATE cashier_shifts SET document_number=(SELECT r.prefix||printf('%0*d',r.digits,COALESCE(NEW.ordinal,r.first_value))
    FROM pos_document_ranges r WHERE r.id=COALESCE(NEW.range_id,'auto:'||NEW.kind||':'||NEW.resource_id))
    WHERE NEW.kind='cashier_shift' AND id=NEW.resource_id AND document_number IS NULL;
  UPDATE sales SET document_number=(SELECT r.prefix||printf('%0*d',r.digits,COALESCE(NEW.ordinal,r.first_value))
    FROM pos_document_ranges r WHERE r.id=COALESCE(NEW.range_id,'auto:'||NEW.kind||':'||NEW.resource_id))
    WHERE NEW.kind='sale' AND id=NEW.resource_id AND document_number IS NULL;
END;

CREATE TRIGGER pos_reserve_document_range INSTEAD OF INSERT ON pos_range_requests BEGIN
  SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM document_series s JOIN pos_profiles p ON p.business_id=s.business_id
    JOIN branches b ON b.id=p.branch_id AND b.business_id=s.business_id
    WHERE s.id=NEW.series_id AND p.id=NEW.profile_id AND b.id=NEW.branch_id
      AND s.table_name=CASE NEW.kind WHEN 'sale' THEN 'sales' WHEN 'working_day' THEN 'working_days' ELSE 'cashier_shifts' END)
    THEN RAISE(ABORT,'INVALID_DOCUMENT_SERIES') END;
  INSERT INTO pos_document_ranges(id,branch_id,profile_id,kind,period,prefix,digits,first_value,last_value,series_id,series_epoch)
  SELECT NEW.id,NEW.branch_id,NEW.profile_id,NEW.kind,period,prefix,digits,high+1,high+NEW.size,id,counter_epoch FROM (
    SELECT fmt.*,max(
      CASE WHEN fmt.current_period=fmt.period THEN fmt.current ELSE 0 END,
      COALESCE((SELECT max(r.last_value) FROM pos_document_ranges r WHERE r.series_id=fmt.id AND r.series_epoch=fmt.counter_epoch AND r.period=fmt.period),0),
      CASE WHEN fmt.allow_duplicate_numbers=1 THEN 0 ELSE COALESCE((SELECT max(r.last_value) FROM pos_document_ranges r JOIN branches b ON b.id=r.branch_id
        WHERE b.business_id=fmt.business_id AND r.kind=NEW.kind AND r.prefix=fmt.prefix),0) END
    ) AS high FROM (
      SELECT s.*,CASE s.reset WHEN 'yearly' THEN strftime('%Y',NEW.business_date) WHEN 'monthly' THEN strftime('%Y%m',NEW.business_date)
        WHEN 'daily' THEN strftime('%Y%m%d',NEW.business_date) ELSE '' END AS period,
        replace(replace(replace(replace(replace(s.template,'{YYYYMMDD}',strftime('%Y%m%d',NEW.business_date)),
          '{YYYYMM}',strftime('%Y%m',NEW.business_date)),'{YYYY}',strftime('%Y',NEW.business_date)),'{MM}',strftime('%m',NEW.business_date)),'{DD}',strftime('%d',NEW.business_date)) AS prefix
      FROM document_series s WHERE s.id=NEW.series_id
    ) fmt
  );
  SELECT CASE WHEN (SELECT last_value FROM pos_document_ranges WHERE id=NEW.id)>999999999999 THEN RAISE(ABORT,'DOCUMENT_SERIES_EXHAUSTED') END;
  UPDATE document_series SET current=(SELECT last_value FROM pos_document_ranges WHERE id=NEW.id),
    current_period=(SELECT period FROM pos_document_ranges WHERE id=NEW.id),updated_at=CURRENT_TIMESTAMP WHERE id=NEW.series_id;
END;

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

DROP TABLE __admin_backup_sales;

DROP TABLE __admin_backup_sale_products;

DROP TABLE __admin_backup_sale_payments;

DROP TABLE __admin_backup_pos_bill_splits;

DROP TABLE __admin_backup_pos_sale_reopens;

DROP TABLE __admin_backup_sale_invoice_shares;

ALTER TABLE sale_products ADD COLUMN unit TEXT;

ALTER TABLE sale_payments ADD COLUMN payment_date TEXT CHECK(payment_date IS NULL OR (length(payment_date)=10 AND date(payment_date)=payment_date));

CREATE TABLE admin_sale_commands (
    business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
    idempotency_key TEXT NOT NULL, request_hash TEXT NOT NULL, actor_id TEXT NOT NULL,
    response_json TEXT NOT NULL DEFAULT '{}', response_status INTEGER NOT NULL,
    state_valid INTEGER NOT NULL CONSTRAINT POS_STATE_CONFLICT CHECK(state_valid=1),
    created_at TEXT NOT NULL, PRIMARY KEY(business_id,idempotency_key)
  );

CREATE TABLE admin_sale_counters (
    business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
    period TEXT NOT NULL, last_value INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY(business_id,period)
  );

PRAGMA defer_foreign_keys=OFF;

INSERT INTO pos_customers(id,business_id,name,is_walk_in)
SELECT 'walkin_'||id,id,'Walk-in',1 FROM businesses b
WHERE NOT EXISTS(SELECT 1 FROM pos_customers c WHERE c.business_id=b.id AND c.is_walk_in=1);

CREATE TRIGGER business_admin_walkin_customer AFTER INSERT ON businesses
BEGIN
  INSERT INTO pos_customers(id,business_id,name,is_walk_in) VALUES('walkin_'||NEW.id,NEW.id,'Walk-in',1)
    ON CONFLICT DO NOTHING;
END;
