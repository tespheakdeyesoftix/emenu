-- A manual reset below previously allocated values explicitly permits reused
-- display numbers. Resource IDs and idempotency keys remain unique.
ALTER TABLE document_series ADD COLUMN allow_duplicate_numbers INTEGER NOT NULL DEFAULT 0
  CHECK(allow_duplicate_numbers IN (0,1));

DROP INDEX working_day_number;
DROP INDEX cashier_shift_number;
DROP INDEX sale_document_number;
CREATE INDEX working_day_number ON working_days(branch_id,document_number) WHERE document_number IS NOT NULL;
CREATE INDEX cashier_shift_number ON cashier_shifts(branch_id,document_number) WHERE document_number IS NOT NULL;
CREATE INDEX sale_document_number ON sales(branch_id,document_number) WHERE document_number IS NOT NULL;

DROP TRIGGER pos_reserve_document_range;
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
