ALTER TABLE payroll_run ADD COLUMN cancelled_at TEXT;
ALTER TABLE payroll_run ADD COLUMN cancelled_by TEXT REFERENCES users(id) ON DELETE SET NULL;

DROP INDEX payroll_run_branch_month;
CREATE UNIQUE INDEX payroll_run_branch_month ON payroll_run(business_id,period_start,branch_id)
  WHERE cancelled_at IS NULL;

DROP INDEX payroll_run_legacy_month;
CREATE UNIQUE INDEX payroll_run_legacy_month ON payroll_run(business_id,period_start)
  WHERE branch_id IS NULL AND cancelled_at IS NULL;
