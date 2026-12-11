ALTER TABLE payroll_component ADD COLUMN sort_position INTEGER NOT NULL DEFAULT 100 CHECK (sort_position>0);

UPDATE payroll_component SET sort_position=CASE code
  WHEN 'BASIC_SALARY' THEN 1
  WHEN 'STANDARD_COMMISSION' THEN 2
  WHEN 'OT_COMMISSION' THEN 3
  WHEN 'OVERTIME_PAY' THEN 4
  WHEN 'BONUS' THEN 5
  WHEN 'DEDUCTION' THEN 6
  ELSE sort_position END;

ALTER TABLE payroll_payslip_line ADD COLUMN is_reduction INTEGER NOT NULL DEFAULT 0
  CHECK (is_reduction=0 OR (is_reduction=1 AND source='manual' AND source_key IS NOT NULL AND source_key LIKE 'inline/%'));
