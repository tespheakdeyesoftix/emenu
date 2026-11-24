ALTER TABLE branches ADD COLUMN document_series_json TEXT CHECK (json_valid(document_series_json) OR document_series_json IS NULL);
ALTER TABLE branches ADD COLUMN document_series_revision INTEGER NOT NULL DEFAULT 0;
ALTER TABLE working_days ADD COLUMN document_number TEXT;
ALTER TABLE cashier_shifts ADD COLUMN document_number TEXT;
ALTER TABLE sales ADD COLUMN document_number TEXT;

CREATE UNIQUE INDEX working_day_number ON working_days(branch_id,document_number) WHERE document_number IS NOT NULL;
CREATE UNIQUE INDEX cashier_shift_number ON cashier_shifts(branch_id,document_number) WHERE document_number IS NOT NULL;
CREATE UNIQUE INDEX sale_document_number ON sales(branch_id,document_number) WHERE document_number IS NOT NULL;

-- The range keeps its formatting even when a disconnected register uploads after a settings change.
CREATE TABLE pos_document_ranges (
  id TEXT PRIMARY KEY NOT NULL,
  branch_id TEXT NOT NULL REFERENCES branches(id) ON DELETE CASCADE,
  profile_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK(kind IN ('working_day','cashier_shift','sale')),
  period TEXT NOT NULL,
  prefix TEXT NOT NULL,
  digits INTEGER NOT NULL,
  first_value INTEGER NOT NULL,
  last_value INTEGER NOT NULL CHECK(last_value >= first_value AND first_value > 0)
);
CREATE INDEX pos_range_period ON pos_document_ranges(branch_id,kind,period,last_value);
CREATE INDEX pos_range_prefix ON pos_document_ranges(branch_id,kind,prefix,last_value);

CREATE VIEW pos_range_requests(id,branch_id,profile_id,kind,business_date,size) AS
SELECT NULL,NULL,NULL,NULL,NULL,NULL WHERE 0;

CREATE TRIGGER pos_reserve_document_range INSTEAD OF INSERT ON pos_range_requests BEGIN
  INSERT INTO pos_document_ranges(id,branch_id,profile_id,kind,period,prefix,digits,first_value,last_value)
  SELECT NEW.id,NEW.branch_id,NEW.profile_id,NEW.kind,period,prefix,digits,high+1,high+NEW.size FROM (
    SELECT fmt.*,max(
      coalesce((SELECT max(r.last_value) FROM pos_document_ranges r WHERE r.branch_id=NEW.branch_id AND r.kind=NEW.kind AND r.period=fmt.period),0),
      coalesce((SELECT max(r.last_value) FROM pos_document_ranges r WHERE r.branch_id=NEW.branch_id AND r.kind=NEW.kind AND r.prefix=fmt.prefix),0)
    ) AS high FROM (
      SELECT CASE WHEN instr(pattern,'{YYYYMM}') THEN strftime('%Y%m',NEW.business_date)
        WHEN instr(pattern,'{YYYY}') THEN strftime('%Y',NEW.business_date) ELSE '' END AS period,
        replace(replace(pattern,'{YYYYMM}',strftime('%Y%m',NEW.business_date)),'{YYYY}',strftime('%Y',NEW.business_date)) AS prefix,digits
      FROM (SELECT json_extract(j.value,'$.pattern') AS pattern,json_extract(j.value,'$.digits') AS digits
        FROM branches b,json_each(b.document_series_json) j WHERE b.id=NEW.branch_id AND j.key=NEW.kind)
    ) fmt
  );
END;

-- Every issuance is part of the same D1 batch as the document and its idempotency record.
CREATE VIEW pos_document_requests(resource_id,branch_id,profile_id,kind,business_date,range_id,ordinal) AS
SELECT NULL,NULL,NULL,NULL,NULL,NULL,NULL WHERE 0;

CREATE TRIGGER pos_issue_document INSTEAD OF INSERT ON pos_document_requests BEGIN
  INSERT INTO pos_range_requests SELECT 'auto:'||NEW.kind||':'||NEW.resource_id,NEW.branch_id,NEW.profile_id,NEW.kind,NEW.business_date,1
    WHERE NEW.range_id IS NULL;
  SELECT CASE WHEN NEW.range_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM pos_document_ranges r WHERE r.id=NEW.range_id AND r.branch_id=NEW.branch_id
      AND r.profile_id=NEW.profile_id AND r.kind=NEW.kind AND NEW.ordinal BETWEEN r.first_value AND r.last_value
      AND r.period=substr(replace(NEW.business_date,'-',''),1,length(r.period))
  ) THEN RAISE(ABORT,'INVALID_DOCUMENT_RANGE') END;
  UPDATE working_days SET document_number=(SELECT r.prefix||printf('%0*d',r.digits,coalesce(NEW.ordinal,r.first_value))
    FROM pos_document_ranges r WHERE r.id=coalesce(NEW.range_id,'auto:'||NEW.kind||':'||NEW.resource_id))
    WHERE NEW.kind='working_day' AND id=NEW.resource_id AND document_number IS NULL;
  UPDATE cashier_shifts SET document_number=(SELECT r.prefix||printf('%0*d',r.digits,coalesce(NEW.ordinal,r.first_value))
    FROM pos_document_ranges r WHERE r.id=coalesce(NEW.range_id,'auto:'||NEW.kind||':'||NEW.resource_id))
    WHERE NEW.kind='cashier_shift' AND id=NEW.resource_id AND document_number IS NULL;
  UPDATE sales SET document_number=(SELECT r.prefix||printf('%0*d',r.digits,coalesce(NEW.ordinal,r.first_value))
    FROM pos_document_ranges r WHERE r.id=coalesce(NEW.range_id,'auto:'||NEW.kind||':'||NEW.resource_id))
    WHERE NEW.kind='sale' AND id=NEW.resource_id AND document_number IS NULL;
END;
