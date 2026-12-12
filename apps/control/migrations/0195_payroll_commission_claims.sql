CREATE UNIQUE INDEX payroll_payslip_line_business_id ON payroll_payslip_line(business_id,id);

CREATE TABLE payroll_commission_claim (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  payslip_line_id TEXT NOT NULL,
  sale_product_id TEXT NOT NULL,
  employee_id TEXT NOT NULL,
  rate_type TEXT NOT NULL CHECK (rate_type IN ('standard_rate','ot_rate')),
  sale_id TEXT NOT NULL,
  earning_branch_id TEXT NOT NULL,
  original_minor INTEGER NOT NULL CHECK (typeof(original_minor)='integer' AND original_minor>=0),
  original_currency TEXT NOT NULL CHECK (original_currency IN ('USD','KHR')),
  exchange_rate TEXT,
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor>=0),
  issued_at TEXT,
  UNIQUE (business_id,payslip_line_id,sale_product_id,employee_id,rate_type),
  FOREIGN KEY (business_id,payslip_line_id) REFERENCES payroll_payslip_line(business_id,id) ON DELETE CASCADE
);

-- The POS identifiers survive a POS correction or deletion so the earning remains issued.
-- Drafts may reference the same earning. Only one row can become issued.
CREATE UNIQUE INDEX payroll_commission_issued_once
  ON payroll_commission_claim(business_id,sale_product_id,employee_id,rate_type) WHERE issued_at IS NOT NULL;
CREATE INDEX payroll_commission_issued_sale
  ON payroll_commission_claim(business_id,sale_id) WHERE issued_at IS NOT NULL;

-- Preserve draft snapshots and mark already finalized earnings as issued, even without a payment record.
INSERT INTO payroll_commission_claim (
  id,business_id,payslip_line_id,sale_product_id,employee_id,rate_type,sale_id,earning_branch_id,
  original_minor,original_currency,exchange_rate,amount_minor,issued_at
)
SELECT ref.value->>'id',l.business_id,l.id,ref.value->>'saleLineId',p.employee_id,
  CASE l.component_code WHEN 'STANDARD_COMMISSION' THEN 'standard_rate' ELSE 'ot_rate' END,
  ref.value->>'saleId',ref.value->>'earningBranchId',ref.value->>'originalMinor',ref.value->>'originalCurrency',
  ref.value->>'exchangeRate',ref.value->>'amountMinor',r.finalized_at
FROM payroll_payslip_line l
JOIN payroll_payslip p ON p.business_id=l.business_id AND p.id=l.payslip_id
JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
JOIN json_each(l.commission_refs_json) ref
WHERE l.source='commission_total' AND ref.value->>'sourceKey' IS NOT NULL;

-- Older manually entered commissions contribute to totals without claiming a POS earning.
ALTER TABLE payroll_payslip_line ADD COLUMN legacy_commission_minor INTEGER NOT NULL DEFAULT 0
  CHECK (typeof(legacy_commission_minor)='integer' AND (source='commission_total' OR legacy_commission_minor=0));
UPDATE payroll_payslip_line SET legacy_commission_minor=coalesce((
  SELECT sum(value->>'amountMinor') FROM json_each(commission_refs_json) WHERE value->>'sourceKey' IS NULL
),0)
WHERE source='commission_total';

ALTER TABLE payroll_payslip_line DROP COLUMN commission_refs_json;
