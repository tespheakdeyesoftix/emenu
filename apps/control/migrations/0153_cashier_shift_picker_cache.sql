-- Private branch, register and cashier shift choices have their own generation.
-- Ordinary sales, cash movements and shift activity_revision updates leave it intact.
ALTER TABLE businesses ADD COLUMN cashier_picker_token TEXT;

CREATE TRIGGER cashier_picker_branches_insert
AFTER INSERT ON branches
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id = NEW.business_id AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_branches_update
AFTER UPDATE OF id, business_id, name ON branches
WHEN OLD.id IS NOT NEW.id
  OR OLD.business_id IS NOT NEW.business_id
  OR OLD.name IS NOT NEW.name
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id IN (OLD.business_id, NEW.business_id) AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_branches_delete
AFTER DELETE ON branches
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id = OLD.business_id AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_pos_profiles_insert
AFTER INSERT ON pos_profiles
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id = NEW.business_id AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_pos_profiles_update
AFTER UPDATE OF id, business_id, branch_id, name ON pos_profiles
WHEN OLD.id IS NOT NEW.id
  OR OLD.business_id IS NOT NEW.business_id
  OR OLD.branch_id IS NOT NEW.branch_id
  OR OLD.name IS NOT NEW.name
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id IN (OLD.business_id, NEW.business_id) AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_pos_profiles_delete
AFTER DELETE ON pos_profiles
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id = OLD.business_id AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_cashier_shifts_insert
AFTER INSERT ON cashier_shifts
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id = NEW.business_id AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_cashier_shifts_update
AFTER UPDATE OF id, business_id, branch_id, profile_id, working_day_id, document_number, business_date, opened_at, closed_at ON cashier_shifts
WHEN OLD.id IS NOT NEW.id
  OR OLD.business_id IS NOT NEW.business_id
  OR OLD.branch_id IS NOT NEW.branch_id
  OR OLD.profile_id IS NOT NEW.profile_id
  OR OLD.working_day_id IS NOT NEW.working_day_id
  OR OLD.document_number IS NOT NEW.document_number
  OR OLD.business_date IS NOT NEW.business_date
  OR OLD.opened_at IS NOT NEW.opened_at
  OR OLD.closed_at IS NOT NEW.closed_at
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id IN (OLD.business_id, NEW.business_id) AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_cashier_shifts_delete
AFTER DELETE ON cashier_shifts
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id = OLD.business_id AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_working_days_insert
AFTER INSERT ON working_days
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id = NEW.business_id AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_working_days_update
AFTER UPDATE OF id, business_id, business_date ON working_days
WHEN OLD.id IS NOT NEW.id
  OR OLD.business_id IS NOT NEW.business_id
  OR OLD.business_date IS NOT NEW.business_date
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id IN (OLD.business_id, NEW.business_id) AND cashier_picker_token IS NOT NULL;
END;

CREATE TRIGGER cashier_picker_working_days_delete
AFTER DELETE ON working_days
BEGIN
  UPDATE businesses SET cashier_picker_token = NULL WHERE id = OLD.business_id AND cashier_picker_token IS NOT NULL;
END;
