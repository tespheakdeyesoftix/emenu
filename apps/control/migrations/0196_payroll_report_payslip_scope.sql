-- Locate the payslips for each matched run without scanning the business's payroll history.
CREATE INDEX IF NOT EXISTS payroll_payslip_by_run_branch
  ON payroll_payslip(business_id,run_id,branch_id);
