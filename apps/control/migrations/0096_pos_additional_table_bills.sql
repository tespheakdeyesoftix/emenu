ALTER TABLE sales ADD COLUMN additional_table_bill INTEGER NOT NULL DEFAULT 0
  CHECK (additional_table_bill IN (0, 1));

DROP INDEX idx_pos_open_table_bill;
CREATE INDEX idx_pos_open_table_bill ON sales(business_id,profile_id,table_id)
  WHERE table_id IS NOT NULL AND status IN ('open','submitted','bill_requested');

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
