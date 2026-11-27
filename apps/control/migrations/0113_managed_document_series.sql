-- Business-owned series. Existing issued numbers and reserved offline ranges are preserved.
CREATE TABLE document_series (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 1 AND 120),
  table_name TEXT NOT NULL CHECK(table_name IN ('working_days','cashier_shifts','sales','orders')),
  template TEXT NOT NULL CHECK(length(template) BETWEEN 1 AND 80),
  reset TEXT NOT NULL CHECK(reset IN ('yearly','monthly','daily','continues')),
  digits INTEGER NOT NULL CHECK(digits BETWEEN 1 AND 12),
  current INTEGER NOT NULL DEFAULT 0 CHECK(current BETWEEN 0 AND 999999999999),
  current_period TEXT NOT NULL DEFAULT '',
  counter_epoch INTEGER NOT NULL DEFAULT 1,
  revision INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  legacy_branch_id TEXT
);
CREATE INDEX document_series_business ON document_series(business_id,table_name,name,id);
ALTER TABLE pos_document_ranges ADD COLUMN series_id TEXT REFERENCES document_series(id) ON DELETE SET NULL;
ALTER TABLE pos_document_ranges ADD COLUMN series_epoch INTEGER NOT NULL DEFAULT 1;
CREATE INDEX pos_range_series_period ON pos_document_ranges(series_id,series_epoch,period,last_value);

INSERT INTO document_series(id,business_id,name,table_name,template,reset,digits,legacy_branch_id)
SELECT 'ds_'||lower(hex(randomblob(16))),b.business_id,b.name||' · '||kind.label,kind.table_name,
  COALESCE(NULLIF(json_extract(b.document_series_json,'$.'||kind.kind||'.pattern'),''),kind.template),
  CASE WHEN instr(COALESCE(json_extract(b.document_series_json,'$.'||kind.kind||'.pattern'),kind.template),'{YYYYMM}')>0 THEN 'monthly'
       WHEN instr(COALESCE(json_extract(b.document_series_json,'$.'||kind.kind||'.pattern'),kind.template),'{YYYY}')>0 THEN 'yearly' ELSE 'continues' END,
  COALESCE(json_extract(b.document_series_json,'$.'||kind.kind||'.digits'),kind.digits),b.id
FROM branches b CROSS JOIN (
  SELECT 'working_day' AS kind,'working_days' AS table_name,'Working day' AS label,'WD-{YYYY}-' AS template,4 AS digits
  UNION ALL SELECT 'cashier_shift','cashier_shifts','Cashier shift','SH-',4
  UNION ALL SELECT 'sale','sales','Sale','INV-{YYYYMM}-',6
) kind;

-- Businesses without a branch also receive usable defaults.
INSERT INTO document_series(id,business_id,name,table_name,template,reset,digits)
SELECT 'ds_'||lower(hex(randomblob(16))),b.id,kind.name,kind.table_name,kind.template,kind.reset,kind.digits
FROM businesses b CROSS JOIN (
  SELECT 'Working day' AS name,'working_days' AS table_name,'WD-{YYYY}-' AS template,'yearly' AS reset,4 AS digits
  UNION ALL SELECT 'Cashier shift','cashier_shifts','SH-','continues',4
  UNION ALL SELECT 'Sale','sales','INV-{YYYYMM}-','monthly',6
) kind WHERE NOT EXISTS(SELECT 1 FROM branches branch WHERE branch.business_id=b.id);

UPDATE pos_document_ranges AS r SET series_id=(SELECT s.id FROM document_series s
  WHERE s.legacy_branch_id=r.branch_id AND s.table_name=CASE r.kind WHEN 'sale' THEN 'sales' WHEN 'working_day' THEN 'working_days' ELSE 'cashier_shifts' END);
UPDATE document_series AS s SET current_period=COALESCE((SELECT max(period) FROM pos_document_ranges r WHERE r.series_id=s.id),'');
UPDATE document_series AS s SET current=COALESCE((SELECT max(last_value) FROM pos_document_ranges r WHERE r.series_id=s.id AND r.period=s.current_period),0);

UPDATE pos_profiles SET
 config_json=json_set(config_json,
   '$.working_day_series_id',(SELECT id FROM document_series WHERE legacy_branch_id=pos_profiles.branch_id AND table_name='working_days'),
   '$.cashier_shift_series_id',(SELECT id FROM document_series WHERE legacy_branch_id=pos_profiles.branch_id AND table_name='cashier_shifts'),
   '$.sale_series_id',(SELECT id FROM document_series WHERE legacy_branch_id=pos_profiles.branch_id AND table_name='sales'),
   '$.allow_close_working_day',json('true'),'$.sale_document_number_on','print_bill'),
 pending_config_json=CASE WHEN pending_config_json IS NULL THEN NULL ELSE json_set(pending_config_json,
   '$.working_day_series_id',(SELECT id FROM document_series WHERE legacy_branch_id=pos_profiles.branch_id AND table_name='working_days'),
   '$.cashier_shift_series_id',(SELECT id FROM document_series WHERE legacy_branch_id=pos_profiles.branch_id AND table_name='cashier_shifts'),
   '$.sale_series_id',(SELECT id FROM document_series WHERE legacy_branch_id=pos_profiles.branch_id AND table_name='sales'),
   '$.allow_close_working_day',json('true'),'$.sale_document_number_on','print_bill') END,
 version=version+1;
ALTER TABLE document_series DROP COLUMN legacy_branch_id;

CREATE TRIGGER business_default_document_series AFTER INSERT ON businesses BEGIN
  INSERT INTO document_series(id,business_id,name,table_name,template,reset,digits) VALUES
    ('ds_'||lower(hex(randomblob(16))),NEW.id,'Working day','working_days','WD-{YYYY}-','yearly',4),
    ('ds_'||lower(hex(randomblob(16))),NEW.id,'Cashier shift','cashier_shifts','SH-','continues',4),
    ('ds_'||lower(hex(randomblob(16))),NEW.id,'Sale','sales','INV-{YYYYMM}-','monthly',6);
END;

CREATE TRIGGER document_series_refresh_profiles AFTER UPDATE OF revision ON document_series
WHEN NEW.revision<>OLD.revision BEGIN
  UPDATE pos_profiles SET version=version+1 WHERE business_id=NEW.business_id AND EXISTS(
    SELECT 1 FROM json_each(json_array(config_json,pending_config_json)) config WHERE NEW.id IN (
      json_extract(config.value,'$.working_day_series_id'),json_extract(config.value,'$.cashier_shift_series_id'),json_extract(config.value,'$.sale_series_id')));
END;
CREATE TRIGGER document_series_protect_delete BEFORE DELETE ON document_series
WHEN EXISTS(SELECT 1 FROM businesses WHERE id=OLD.business_id) AND EXISTS(SELECT 1 FROM pos_profiles p,json_each(json_array(p.config_json,p.pending_config_json)) config
  WHERE p.business_id=OLD.business_id AND OLD.id IN (json_extract(config.value,'$.working_day_series_id'),json_extract(config.value,'$.cashier_shift_series_id'),json_extract(config.value,'$.sale_series_id')))
BEGIN SELECT RAISE(ABORT,'DOCUMENT_SERIES_IN_USE'); END;
CREATE TRIGGER document_series_protect_table BEFORE UPDATE OF table_name,business_id ON document_series
WHEN (NEW.table_name<>OLD.table_name OR NEW.business_id<>OLD.business_id) AND (
  EXISTS(SELECT 1 FROM pos_document_ranges WHERE series_id=OLD.id) OR
  EXISTS(SELECT 1 FROM pos_profiles p,json_each(json_array(p.config_json,p.pending_config_json)) config
    WHERE p.business_id=OLD.business_id AND OLD.id IN (json_extract(config.value,'$.working_day_series_id'),json_extract(config.value,'$.cashier_shift_series_id'),json_extract(config.value,'$.sale_series_id'))))
BEGIN SELECT RAISE(ABORT,'DOCUMENT_SERIES_IN_USE'); END;

DROP TRIGGER pos_issue_document;
DROP TRIGGER pos_reserve_document_range;
DROP VIEW pos_document_requests;
DROP VIEW pos_range_requests;
CREATE VIEW pos_range_requests(id,branch_id,profile_id,kind,business_date,size,series_id) AS
SELECT NULL,NULL,NULL,NULL,NULL,NULL,NULL WHERE 0;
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
      COALESCE((SELECT max(r.last_value) FROM pos_document_ranges r JOIN branches b ON b.id=r.branch_id
        WHERE b.business_id=fmt.business_id AND r.kind=NEW.kind AND r.prefix=fmt.prefix),0)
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
CREATE VIEW pos_document_requests(resource_id,branch_id,profile_id,kind,business_date,range_id,ordinal,series_id) AS
SELECT NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL WHERE 0;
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
