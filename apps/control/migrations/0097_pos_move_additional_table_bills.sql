DROP TRIGGER pos_table_bill_move_guard;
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
