ALTER TABLE employee_salary_advance ADD COLUMN payment_type_id TEXT;
ALTER TABLE employee_salary_advance ADD COLUMN payment_type_name TEXT
  CHECK ((payment_type_id IS NULL) = (payment_type_name IS NULL));

ALTER TABLE employee_salary_advance_repayment ADD COLUMN payment_type_id TEXT;
ALTER TABLE employee_salary_advance_repayment ADD COLUMN payment_type_name TEXT
  CHECK ((payment_type_id IS NULL) = (payment_type_name IS NULL) AND (method<>'payroll' OR payment_type_id IS NULL));
