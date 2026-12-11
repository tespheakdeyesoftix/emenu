ALTER TABLE payroll_component ADD COLUMN is_visible INTEGER NOT NULL DEFAULT 1 CHECK (is_visible IN (0,1));
ALTER TABLE businesses ADD COLUMN payroll_components_revision INTEGER NOT NULL DEFAULT 0;

CREATE INDEX payroll_component_usage ON payroll_payslip_line(business_id,component_code);
