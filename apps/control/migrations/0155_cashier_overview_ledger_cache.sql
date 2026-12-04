-- Cache only ledger totals and payment configuration for an individual shift.
-- Deleting a revision invalidates all cached calculations started with that revision.
CREATE TABLE cashier_overview_ledger_revisions (
  shift_id TEXT PRIMARY KEY NOT NULL REFERENCES cashier_shifts(id) ON DELETE CASCADE,
  token TEXT NOT NULL
);

CREATE TRIGGER cashier_ledger_sales_insert
AFTER INSERT ON sales
WHEN (NEW.shift_id IS NOT NULL AND NEW.status='paid')
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (NEW.shift_id);
END;

CREATE TRIGGER cashier_ledger_sales_update
AFTER UPDATE ON sales
WHEN (OLD.shift_id IS NOT NULL AND OLD.status='paid') OR (NEW.shift_id IS NOT NULL AND NEW.status='paid')
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (OLD.shift_id, NEW.shift_id);
END;

CREATE TRIGGER cashier_ledger_sales_delete
AFTER DELETE ON sales
WHEN (OLD.shift_id IS NOT NULL AND OLD.status='paid')
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (OLD.shift_id);
END;

CREATE TRIGGER cashier_ledger_sale_payments_insert
AFTER INSERT ON sale_payments
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (SELECT shift_id FROM sales WHERE id IN (NEW.sale_id) AND status='paid');
END;

CREATE TRIGGER cashier_ledger_sale_payments_update
AFTER UPDATE ON sale_payments
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (SELECT shift_id FROM sales WHERE id IN (OLD.sale_id, NEW.sale_id) AND status='paid');
END;

CREATE TRIGGER cashier_ledger_sale_payments_delete
AFTER DELETE ON sale_payments
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (SELECT shift_id FROM sales WHERE id IN (OLD.sale_id) AND status='paid');
END;

CREATE TRIGGER cashier_ledger_cash_floats_insert
AFTER INSERT ON cash_floats
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (NEW.shift_id);
END;

CREATE TRIGGER cashier_ledger_cash_floats_update
AFTER UPDATE ON cash_floats
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (OLD.shift_id, NEW.shift_id);
END;

CREATE TRIGGER cashier_ledger_cash_floats_delete
AFTER DELETE ON cash_floats
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id IN (OLD.shift_id);
END;

CREATE TRIGGER cashier_ledger_payment_configuration
AFTER UPDATE OF payment_types_json ON cashier_shifts
WHEN OLD.payment_types_json IS NOT NEW.payment_types_json
BEGIN
  DELETE FROM cashier_overview_ledger_revisions WHERE shift_id = NEW.id;
END;
