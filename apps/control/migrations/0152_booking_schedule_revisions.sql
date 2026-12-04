-- An empty branch scope covers calendars displaying all branches. Only a
-- schedule that has actually been read has a revision to invalidate.
CREATE TABLE booking_schedule_revisions (
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  branch_scope TEXT NOT NULL,
  token TEXT NOT NULL,
  PRIMARY KEY (business_id, branch_scope)
) WITHOUT ROWID;

CREATE TRIGGER booking_schedule_insert AFTER INSERT ON bookings BEGIN
  DELETE FROM booking_schedule_revisions WHERE business_id=NEW.business_id AND branch_scope IN ('',NEW.branch_id);
END;
CREATE TRIGGER booking_schedule_update AFTER UPDATE ON bookings BEGIN
  DELETE FROM booking_schedule_revisions WHERE business_id=OLD.business_id AND branch_scope IN ('',OLD.branch_id);
  DELETE FROM booking_schedule_revisions WHERE (NEW.business_id<>OLD.business_id OR NEW.branch_id<>OLD.branch_id)
    AND business_id=NEW.business_id AND branch_scope IN ('',NEW.branch_id);
END;
CREATE TRIGGER booking_schedule_delete AFTER DELETE ON bookings BEGIN
  DELETE FROM booking_schedule_revisions WHERE business_id=OLD.business_id AND branch_scope IN ('',OLD.branch_id);
END;

-- A booking's conflict indicator also depends on other assignments. Include
-- direct assignment edits and cascades when a restaurant table is removed.
CREATE TRIGGER booking_schedule_assignment_insert AFTER INSERT ON booking_tables BEGIN
  DELETE FROM booking_schedule_revisions WHERE (business_id,branch_scope) IN
    (SELECT b.business_id,s.value FROM bookings b,json_each(json_array('',b.branch_id)) s WHERE b.id=NEW.booking_id);
END;
CREATE TRIGGER booking_schedule_assignment_update AFTER UPDATE OF table_id,booking_id ON booking_tables BEGIN
  DELETE FROM booking_schedule_revisions WHERE (business_id,branch_scope) IN
    (SELECT b.business_id,s.value FROM bookings b,json_each(json_array('',b.branch_id)) s WHERE b.id IN (OLD.booking_id,NEW.booking_id));
END;
CREATE TRIGGER booking_schedule_assignment_delete AFTER DELETE ON booking_tables BEGIN
  DELETE FROM booking_schedule_revisions WHERE (business_id,branch_scope) IN
    (SELECT b.business_id,s.value FROM bookings b,json_each(json_array('',b.branch_id)) s WHERE b.id=OLD.booking_id);
END;

CREATE TRIGGER booking_schedule_branch_label AFTER UPDATE OF name ON branches WHEN OLD.name IS NOT NEW.name BEGIN
  DELETE FROM booking_schedule_revisions WHERE business_id=NEW.business_id AND branch_scope IN ('',NEW.id);
END;
CREATE TRIGGER booking_schedule_branch_delete AFTER DELETE ON branches BEGIN
  DELETE FROM booking_schedule_revisions WHERE business_id=OLD.business_id AND branch_scope IN ('',OLD.id);
END;
