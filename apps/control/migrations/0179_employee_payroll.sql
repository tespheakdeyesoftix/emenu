CREATE TABLE payroll_component (
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  code TEXT NOT NULL,
  label TEXT NOT NULL,
  direction TEXT NOT NULL CHECK (direction IN ('earning','deduction')),
  PRIMARY KEY (business_id,code)
);

CREATE TABLE payroll_run (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  period_start TEXT NOT NULL,
  period_end TEXT NOT NULL CHECK (period_end>period_start),
  timezone TEXT NOT NULL,
  settlement_start TEXT NOT NULL,
  settlement_end TEXT NOT NULL CHECK (settlement_end>settlement_start),
  revision INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  finalized_at TEXT,
  finalized_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  UNIQUE (business_id,id),
  UNIQUE (business_id,period_start)
);

CREATE TABLE payroll_payslip (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  run_id TEXT NOT NULL,
  employee_id TEXT NOT NULL,
  employee_name TEXT NOT NULL,
  employee_code TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  branch_name TEXT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('USD','KHR')),
  needs_base INTEGER NOT NULL CHECK (needs_base IN (0,1)),
  gross_minor INTEGER,
  deduction_minor INTEGER,
  net_minor INTEGER,
  CHECK ((gross_minor IS NULL AND deduction_minor IS NULL AND net_minor IS NULL)
      OR (gross_minor IS NOT NULL AND deduction_minor IS NOT NULL AND net_minor IS NOT NULL
        AND gross_minor>=0 AND deduction_minor>=0 AND net_minor=gross_minor-deduction_minor AND net_minor>=0)),
  UNIQUE (business_id,id),
  UNIQUE (business_id,id,branch_id),
  UNIQUE (run_id,employee_id),
  FOREIGN KEY (business_id,run_id) REFERENCES payroll_run(business_id,id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,employee_id) REFERENCES employee(business_id,id) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id) DEFERRABLE INITIALLY DEFERRED
);
CREATE INDEX payroll_employee_history ON payroll_payslip(business_id,employee_id);

CREATE TABLE payroll_payslip_line (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  payslip_id TEXT NOT NULL,
  component_code TEXT NOT NULL,
  label TEXT NOT NULL,
  direction TEXT NOT NULL CHECK (direction IN ('earning','deduction')),
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor>=0),
  reason TEXT,
  source TEXT NOT NULL CHECK (source IN ('salary','pos','manual','refund_review')),
  source_key TEXT,
  sale_line_id TEXT,
  sale_id TEXT,
  earning_branch_id TEXT,
  earning_branch_name TEXT,
  original_minor INTEGER,
  original_currency TEXT CHECK (original_currency IN ('USD','KHR')),
  exchange_rate TEXT,
  claimed_at TEXT,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  updated_at TEXT NOT NULL,
  CHECK (source NOT IN ('pos','refund_review') OR (source_key IS NOT NULL AND sale_line_id IS NOT NULL
    AND sale_id IS NOT NULL AND earning_branch_id IS NOT NULL AND original_minor IS NOT NULL AND original_currency IS NOT NULL)),
  UNIQUE (business_id,payslip_id,source_key),
  FOREIGN KEY (business_id,payslip_id) REFERENCES payroll_payslip(business_id,id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,component_code) REFERENCES payroll_component(business_id,code) DEFERRABLE INITIALLY DEFERRED
);
CREATE UNIQUE INDEX payroll_claimed_source ON payroll_payslip_line(business_id,source_key) WHERE claimed_at IS NOT NULL;

CREATE TABLE payroll_payment (
  business_id TEXT NOT NULL,
  payslip_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor>0),
  paid_on TEXT NOT NULL,
  method TEXT NOT NULL,
  reference TEXT,
  recorded_at TEXT NOT NULL,
  recorded_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  PRIMARY KEY (business_id,payslip_id),
  FOREIGN KEY (business_id,payslip_id,branch_id) REFERENCES payroll_payslip(business_id,id,branch_id) ON DELETE CASCADE
);

CREATE INDEX payroll_sales_settlement ON sales(business_id,settled_at)
  WHERE status='paid' AND reverses_sale_id IS NULL;
