ALTER TABLE payroll_run ADD COLUMN submitted_at TEXT;
ALTER TABLE payroll_run ADD COLUMN submitted_by TEXT REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE payroll_run ADD COLUMN submitted_revision INTEGER;
