ALTER TABLE employee ADD COLUMN allow_payroll_generation INTEGER NOT NULL DEFAULT 1
  CHECK (allow_payroll_generation IN (0,1));
