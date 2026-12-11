CREATE TABLE employee_salary_advance (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('USD','KHR')),
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor>0),
  advanced_on TEXT NOT NULL,
  reason TEXT,
  revision INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  updated_at TEXT NOT NULL,
  UNIQUE (business_id,id),
  FOREIGN KEY (business_id,employee_id) REFERENCES employee(business_id,id) DEFERRABLE INITIALLY DEFERRED,
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id) DEFERRABLE INITIALLY DEFERRED
);
CREATE INDEX employee_salary_advance_history ON employee_salary_advance(business_id,advanced_on DESC,id);
CREATE INDEX employee_salary_advance_employee ON employee_salary_advance(business_id,employee_id);

CREATE TABLE employee_salary_advance_repayment (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  advance_id TEXT NOT NULL,
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor>0),
  method TEXT NOT NULL CHECK (method IN ('cash','bank_transfer','other','payroll')),
  paid_on TEXT,
  reference TEXT,
  payslip_line_id TEXT UNIQUE REFERENCES payroll_payslip_line(id) ON DELETE CASCADE,
  recorded_at TEXT NOT NULL,
  recorded_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  CHECK ((method='payroll' AND payslip_line_id IS NOT NULL AND paid_on IS NULL)
    OR (method<>'payroll' AND payslip_line_id IS NULL AND paid_on IS NOT NULL)),
  FOREIGN KEY (business_id,advance_id) REFERENCES employee_salary_advance(business_id,id) ON DELETE CASCADE
);
CREATE INDEX employee_salary_advance_repayments ON employee_salary_advance_repayment(business_id,advance_id);

CREATE VIEW employee_salary_advance_repayment_status AS
SELECT payment.*,run.id AS run_id,run.period_start,run.revision AS run_revision,
  CASE WHEN payment.method<>'payroll' OR run.finalized_at IS NOT NULL THEN 'paid'
       WHEN run.cancelled_at IS NOT NULL THEN 'cancelled' ELSE 'scheduled' END AS status
FROM employee_salary_advance_repayment payment
LEFT JOIN payroll_payslip_line line ON line.business_id=payment.business_id AND line.id=payment.payslip_line_id
LEFT JOIN payroll_payslip slip ON slip.business_id=line.business_id AND slip.id=line.payslip_id
LEFT JOIN payroll_run run ON run.business_id=slip.business_id AND run.id=slip.run_id;

CREATE TRIGGER employee_salary_advance_repayment_limit BEFORE INSERT ON employee_salary_advance_repayment
WHEN NEW.amount_minor + coalesce((SELECT sum(r.amount_minor) FROM employee_salary_advance_repayment_status r
    WHERE r.business_id=NEW.business_id AND r.advance_id=NEW.advance_id AND r.status<>'cancelled'),0)
  > (SELECT amount_minor FROM employee_salary_advance WHERE business_id=NEW.business_id AND id=NEW.advance_id)
BEGIN
  SELECT RAISE(ABORT,'ADVANCE_REPAYMENT_LIMIT');
END;

INSERT INTO payroll_component(business_id,code,label,direction,sort_position,is_visible)
SELECT business.id,'SALARY_DEDUCTION','Salary Deduction','deduction',coalesce(max(c.sort_position),6)+1,0
FROM businesses business LEFT JOIN payroll_component c ON c.business_id=business.id
GROUP BY business.id
ON CONFLICT(business_id,code) DO NOTHING;
