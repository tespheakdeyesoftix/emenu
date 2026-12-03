-- Extend the existing series registry while preserving counters, offline reservations and sale references.
PRAGMA defer_foreign_keys=ON;
CREATE TABLE __product_series_backup AS SELECT rowid AS __source_rowid,* FROM document_series;
CREATE TABLE __product_series_ranges AS SELECT id,series_id FROM pos_document_ranges WHERE series_id IS NOT NULL;
CREATE TABLE __product_series_sales AS SELECT id,document_series_id FROM sales WHERE document_series_id IS NOT NULL;
DROP TRIGGER document_series_refresh_profiles;
DROP TRIGGER document_series_protect_delete;
DROP TRIGGER document_series_protect_table;
DROP TRIGGER business_default_document_series;
DROP TRIGGER pos_issue_document;
DROP TRIGGER pos_reserve_document_range;
DROP TRIGGER admin_sale_document_range_limit;
DROP TABLE document_series;
CREATE TABLE document_series (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 1 AND 120),
  table_name TEXT NOT NULL CHECK(table_name IN ('working_days','cashier_shifts','sales','orders','products')),
  template TEXT NOT NULL CHECK(length(template) BETWEEN 1 AND 80),
  reset TEXT NOT NULL CHECK(reset IN ('yearly','monthly','daily','continues')),
  digits INTEGER NOT NULL CHECK(digits BETWEEN 1 AND 12),
  current INTEGER NOT NULL DEFAULT 0 CHECK(current BETWEEN 0 AND 999999999999),
  current_period TEXT NOT NULL DEFAULT '',
  counter_epoch INTEGER NOT NULL DEFAULT 1,
  revision INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, allow_duplicate_numbers INTEGER NOT NULL DEFAULT 0
  CHECK(allow_duplicate_numbers IN (0,1)));
INSERT INTO document_series(rowid,id,business_id,name,table_name,template,reset,digits,current,current_period,counter_epoch,revision,created_at,updated_at,allow_duplicate_numbers) SELECT __source_rowid,id,business_id,name,table_name,template,reset,digits,current,current_period,counter_epoch,revision,created_at,updated_at,allow_duplicate_numbers FROM __product_series_backup;
UPDATE pos_document_ranges SET series_id=(SELECT series_id FROM __product_series_ranges b WHERE b.id=pos_document_ranges.id) WHERE id IN (SELECT id FROM __product_series_ranges);
UPDATE sales SET document_series_id=(SELECT document_series_id FROM __product_series_sales b WHERE b.id=sales.id) WHERE id IN (SELECT id FROM __product_series_sales);
DROP TABLE __product_series_backup;
DROP TABLE __product_series_ranges;
DROP TABLE __product_series_sales;
ALTER TABLE categories ADD COLUMN product_code_series_id TEXT REFERENCES document_series(id) ON DELETE SET NULL;
CREATE INDEX idx_categories_product_code_series ON categories(business_id,product_code_series_id);
CREATE INDEX document_series_business ON document_series(business_id,table_name,name,id);
CREATE TRIGGER document_series_refresh_profiles AFTER UPDATE OF revision ON document_series
WHEN NEW.revision<>OLD.revision BEGIN
  UPDATE pos_profiles SET version=version+1 WHERE business_id=NEW.business_id AND EXISTS(
    SELECT 1 FROM json_each(json_array(config_json,pending_config_json)) config WHERE NEW.id IN (
      json_extract(config.value,'$.working_day_series_id'),json_extract(config.value,'$.cashier_shift_series_id'),json_extract(config.value,'$.sale_series_id')));
END;
CREATE TRIGGER document_series_protect_delete BEFORE DELETE ON document_series
WHEN EXISTS(SELECT 1 FROM businesses WHERE id=OLD.business_id) AND (EXISTS(SELECT 1 FROM categories WHERE business_id=OLD.business_id AND product_code_series_id=OLD.id) OR EXISTS(SELECT 1 FROM pos_profiles p,json_each(json_array(p.config_json,p.pending_config_json)) config
  WHERE p.business_id=OLD.business_id AND OLD.id IN (json_extract(config.value,'$.working_day_series_id'),json_extract(config.value,'$.cashier_shift_series_id'),json_extract(config.value,'$.sale_series_id')))
) BEGIN SELECT RAISE(ABORT,'DOCUMENT_SERIES_IN_USE'); END;
CREATE TRIGGER document_series_protect_table BEFORE UPDATE OF table_name,business_id ON document_series
WHEN (NEW.table_name<>OLD.table_name OR NEW.business_id<>OLD.business_id) AND (
  EXISTS(SELECT 1 FROM categories WHERE product_code_series_id=OLD.id) OR
  EXISTS(SELECT 1 FROM pos_document_ranges WHERE series_id=OLD.id) OR
  EXISTS(SELECT 1 FROM pos_profiles p,json_each(json_array(p.config_json,p.pending_config_json)) config
    WHERE p.business_id=OLD.business_id AND OLD.id IN (json_extract(config.value,'$.working_day_series_id'),json_extract(config.value,'$.cashier_shift_series_id'),json_extract(config.value,'$.sale_series_id'))))
BEGIN SELECT RAISE(ABORT,'DOCUMENT_SERIES_IN_USE'); END;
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
CREATE TRIGGER admin_sale_document_range_limit BEFORE INSERT ON pos_document_ranges
WHEN NEW.id LIKE 'admin-sale:%' AND NEW.last_value>999999999999
BEGIN
  SELECT RAISE(ABORT,'DOCUMENT_SERIES_EXHAUSTED');
END;

-- Guard both the series target and tenant at the database boundary.
CREATE TRIGGER category_product_series_insert BEFORE INSERT ON categories
WHEN NEW.product_code_series_id IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM document_series WHERE id=NEW.product_code_series_id AND business_id=NEW.business_id AND table_name='products')
BEGIN SELECT RAISE(ABORT,'CATEGORY_PRODUCT_SERIES_CHANGED'); END;
CREATE TRIGGER category_product_series_update BEFORE UPDATE OF product_code_series_id,business_id ON categories
WHEN NEW.product_code_series_id IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM document_series WHERE id=NEW.product_code_series_id AND business_id=NEW.business_id AND table_name='products')
BEGIN SELECT RAISE(ABORT,'CATEGORY_PRODUCT_SERIES_CHANGED'); END;
CREATE TRIGGER category_parent_insert BEFORE INSERT ON categories WHEN NEW.parent_id IS NOT NULL BEGIN
 SELECT CASE WHEN NEW.parent_id=NEW.id OR NOT EXISTS(SELECT 1 FROM categories WHERE id=NEW.parent_id AND business_id=NEW.business_id)
 THEN RAISE(ABORT,'INVALID_CATEGORY_PARENT') END;
END;
CREATE TRIGGER category_parent_update BEFORE UPDATE OF parent_id,business_id ON categories WHEN NEW.parent_id IS NOT NULL BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM categories WHERE id=NEW.parent_id AND business_id=NEW.business_id)
 OR EXISTS(WITH RECURSIVE ancestors(id) AS (SELECT NEW.parent_id UNION SELECT c.parent_id FROM categories c JOIN ancestors a ON c.id=a.id WHERE c.business_id=NEW.business_id AND c.parent_id IS NOT NULL) SELECT 1 FROM ancestors WHERE id=NEW.id)
 THEN RAISE(ABORT,'INVALID_CATEGORY_PARENT') END;
END;

-- This non-storage view issues a code inside the same transaction as product creation.
CREATE VIEW product_code_requests(product_id,business_id,series_id,business_date) AS SELECT NULL,NULL,NULL,NULL WHERE 0;
CREATE TRIGGER issue_product_code INSTEAD OF INSERT ON product_code_requests BEGIN
 SELECT CASE WHEN NOT EXISTS(
  SELECT 1 FROM products p JOIN document_series s ON s.id=NEW.series_id AND s.business_id=p.business_id AND s.table_name='products'
  WHERE p.id=NEW.product_id AND p.business_id=NEW.business_id AND p.code IS NULL
  AND NEW.series_id=(WITH RECURSIVE ancestors(id,parent_id,series_id,depth,path) AS (
   SELECT c.id,c.parent_id,c.product_code_series_id,0,'|'||c.id||'|' FROM categories c WHERE c.id=p.category_id AND c.business_id=NEW.business_id
   UNION ALL SELECT c.id,c.parent_id,c.product_code_series_id,a.depth+1,a.path||c.id||'|' FROM categories c JOIN ancestors a ON c.id=a.parent_id
    WHERE c.business_id=NEW.business_id AND instr(a.path,'|'||c.id||'|')=0)
   SELECT series_id FROM ancestors WHERE series_id IS NOT NULL ORDER BY depth LIMIT 1))
 THEN RAISE(ABORT,'CATEGORY_PRODUCT_SERIES_CHANGED') END;
  SELECT CASE WHEN EXISTS(SELECT 1 FROM document_series WHERE id=NEW.series_id AND current>=999999999999 AND current_period=CASE reset WHEN 'yearly' THEN strftime('%Y',NEW.business_date) WHEN 'monthly' THEN strftime('%Y%m',NEW.business_date) WHEN 'daily' THEN strftime('%Y%m%d',NEW.business_date) ELSE '' END) THEN RAISE(ABORT,'PRODUCT_CODE_SERIES_EXHAUSTED') END;
 UPDATE document_series SET current=(
  WITH format AS (
   SELECT s.*,CASE reset WHEN 'yearly' THEN strftime('%Y',NEW.business_date) WHEN 'monthly' THEN strftime('%Y%m',NEW.business_date) WHEN 'daily' THEN strftime('%Y%m%d',NEW.business_date) ELSE '' END AS period,
    replace(replace(replace(replace(replace(template,'{YYYYMMDD}',strftime('%Y%m%d',NEW.business_date)),'{YYYYMM}',strftime('%Y%m',NEW.business_date)),'{YYYY}',strftime('%Y',NEW.business_date)),'{MM}',strftime('%m',NEW.business_date)),'{DD}',strftime('%d',NEW.business_date)) AS prefix
    FROM document_series s WHERE s.id=NEW.series_id AND s.business_id=NEW.business_id),
  used(n) AS (
   SELECT CAST(substr(p.code,length(f.prefix)+1) AS INTEGER) FROM products p,format f
   WHERE p.business_id=NEW.business_id AND p.code=f.prefix||printf('%0*d',f.digits,CAST(substr(p.code,length(f.prefix)+1) AS INTEGER)) COLLATE NOCASE),
  candidates(n) AS (
   SELECT CASE WHEN current_period=period THEN current+1 ELSE 1 END FROM format
   UNION SELECT n+1 FROM used,format WHERE n>=CASE WHEN current_period=period THEN current+1 ELSE 1 END),
  available(n) AS (SELECT n FROM candidates WHERE n BETWEEN 1 AND 999999999999 AND NOT EXISTS(SELECT 1 FROM used WHERE used.n=candidates.n))
  SELECT COALESCE(min(n),999999999999) FROM available),
 current_period=CASE reset WHEN 'yearly' THEN strftime('%Y',NEW.business_date) WHEN 'monthly' THEN strftime('%Y%m',NEW.business_date) WHEN 'daily' THEN strftime('%Y%m%d',NEW.business_date) ELSE '' END,
 updated_at=CURRENT_TIMESTAMP WHERE id=NEW.series_id AND business_id=NEW.business_id;
 SELECT CASE WHEN EXISTS(SELECT 1 FROM products p JOIN document_series s ON s.id=NEW.series_id WHERE p.business_id=NEW.business_id
  AND p.code=replace(replace(replace(replace(replace(s.template,'{YYYYMMDD}',strftime('%Y%m%d',NEW.business_date)),'{YYYYMM}',strftime('%Y%m',NEW.business_date)),'{YYYY}',strftime('%Y',NEW.business_date)),'{MM}',strftime('%m',NEW.business_date)),'{DD}',strftime('%d',NEW.business_date))||printf('%0*d',s.digits,s.current) COLLATE NOCASE)
 THEN RAISE(ABORT,'PRODUCT_CODE_SERIES_EXHAUSTED') END;
 UPDATE products SET code=(SELECT replace(replace(replace(replace(replace(template,'{YYYYMMDD}',strftime('%Y%m%d',NEW.business_date)),'{YYYYMM}',strftime('%Y%m',NEW.business_date)),'{YYYY}',strftime('%Y',NEW.business_date)),'{MM}',strftime('%m',NEW.business_date)),'{DD}',strftime('%d',NEW.business_date))||printf('%0*d',digits,current) FROM document_series WHERE id=NEW.series_id AND business_id=NEW.business_id)
 WHERE id=NEW.product_id AND business_id=NEW.business_id AND code IS NULL;
 SELECT CASE WHEN (SELECT length(code) FROM products WHERE id=NEW.product_id)>64 THEN RAISE(ABORT,'PRODUCT_CODE_TOO_LONG') END;
END;
