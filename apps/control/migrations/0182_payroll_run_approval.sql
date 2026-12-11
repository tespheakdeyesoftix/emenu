ALTER TABLE payroll_run ADD COLUMN approved_at TEXT;
ALTER TABLE payroll_run ADD COLUMN approved_by TEXT REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE payroll_run ADD COLUMN approved_revision INTEGER;
