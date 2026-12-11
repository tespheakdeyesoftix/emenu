CREATE TABLE payroll_commission_detail (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  payslip_id TEXT NOT NULL,
  component_code TEXT NOT NULL CHECK (component_code IN ('STANDARD_COMMISSION','OT_COMMISSION')),
  label TEXT NOT NULL,
  direction TEXT NOT NULL CHECK (direction IN ('earning','deduction')),
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor>=0),
  reason TEXT,
  source TEXT NOT NULL CHECK (source IN ('pos','manual')),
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
  is_reduction INTEGER NOT NULL DEFAULT 0 CHECK (is_reduction IN (0,1) AND (is_reduction=0 OR source='manual')),
  CHECK (source<>'pos' OR (source_key IS NOT NULL AND sale_line_id IS NOT NULL AND sale_id IS NOT NULL
    AND earning_branch_id IS NOT NULL AND original_minor IS NOT NULL AND original_currency IS NOT NULL)),
  UNIQUE (business_id,payslip_id,source_key),
  FOREIGN KEY (business_id,payslip_id) REFERENCES payroll_payslip(business_id,id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,component_code) REFERENCES payroll_component(business_id,code) DEFERRABLE INITIALLY DEFERRED
);
CREATE UNIQUE INDEX payroll_claimed_commission ON payroll_commission_detail(business_id,source_key) WHERE claimed_at IS NOT NULL;

INSERT INTO payroll_commission_detail (
  id,business_id,payslip_id,component_code,label,direction,amount_minor,reason,source,source_key,
  sale_line_id,sale_id,earning_branch_id,earning_branch_name,original_minor,original_currency,exchange_rate,
  claimed_at,created_by,updated_at,is_reduction
)
SELECT id,business_id,payslip_id,component_code,label,direction,amount_minor,reason,
  CASE WHEN source='pos' THEN 'pos' ELSE 'manual' END,source_key,
  sale_line_id,sale_id,earning_branch_id,earning_branch_name,original_minor,original_currency,exchange_rate,
  claimed_at,created_by,updated_at,is_reduction
FROM payroll_payslip_line WHERE component_code IN ('STANDARD_COMMISSION','OT_COMMISSION');

ALTER TABLE payroll_payslip_line RENAME TO payroll_payslip_line_legacy;

CREATE TABLE payroll_payslip_line (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  payslip_id TEXT NOT NULL,
  component_code TEXT NOT NULL,
  label TEXT NOT NULL,
  direction TEXT NOT NULL CHECK (direction IN ('earning','deduction')),
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor>=0),
  reason TEXT,
  source TEXT NOT NULL CHECK (source IN ('salary','commission_total','manual','refund_review')),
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
  is_reduction INTEGER NOT NULL DEFAULT 0 CHECK (is_reduction=0 OR (is_reduction=1 AND
    (source='commission_total' OR (source='manual' AND source_key IS NOT NULL AND source_key LIKE 'inline/%')))),
  CHECK ((source='commission_total')=(component_code IN ('STANDARD_COMMISSION','OT_COMMISSION'))),
  CHECK (source<>'commission_total' OR (source_key IS NOT NULL AND source_key='commission-total/'||component_code)),
  CHECK (source<>'refund_review' OR (source_key IS NOT NULL AND sale_line_id IS NOT NULL AND sale_id IS NOT NULL
    AND earning_branch_id IS NOT NULL AND original_minor IS NOT NULL AND original_currency IS NOT NULL)),
  UNIQUE (business_id,payslip_id,source_key),
  FOREIGN KEY (business_id,payslip_id) REFERENCES payroll_payslip(business_id,id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,component_code) REFERENCES payroll_component(business_id,code) DEFERRABLE INITIALLY DEFERRED
);

INSERT INTO payroll_payslip_line
SELECT * FROM payroll_payslip_line_legacy WHERE component_code NOT IN ('STANDARD_COMMISSION','OT_COMMISSION');

WITH totals AS (
  SELECT business_id,payslip_id,component_code,min(label) AS label,max(updated_at) AS updated_at,
    sum(CASE WHEN is_reduction=1 THEN -amount_minor ELSE amount_minor END) AS amount
  FROM payroll_commission_detail GROUP BY business_id,payslip_id,component_code
)
INSERT INTO payroll_payslip_line
  (id,business_id,payslip_id,component_code,label,direction,amount_minor,source,source_key,updated_at,is_reduction)
SELECT 'payline_'||lower(hex(randomblob(16))),p.business_id,p.id,c.code,coalesce(t.label,c.label),c.direction,
  abs(coalesce(t.amount,0)),'commission_total','commission-total/'||c.code,coalesce(t.updated_at,r.created_at),coalesce(t.amount,0)<0
FROM payroll_payslip p
JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
JOIN payroll_component c ON c.business_id=p.business_id AND c.code IN ('STANDARD_COMMISSION','OT_COMMISSION')
LEFT JOIN totals t ON t.business_id=p.business_id AND t.payslip_id=p.id AND t.component_code=c.code;

DROP TABLE payroll_payslip_line_legacy;
CREATE UNIQUE INDEX payroll_claimed_source ON payroll_payslip_line(business_id,source_key) WHERE claimed_at IS NOT NULL;
CREATE INDEX payroll_component_usage ON payroll_payslip_line(business_id,component_code);
