CREATE TABLE sale_product_commission_new (
  business_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  sale_product_id TEXT NOT NULL REFERENCES sale_products(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL,
  rate_type TEXT NOT NULL CHECK (rate_type IN ('standard_rate','ot_rate')),
  rate_minor INTEGER NOT NULL CHECK (typeof(rate_minor)='integer' AND rate_minor>=0),
  duration_min INTEGER CHECK (duration_min IS NULL OR (typeof(duration_min)='integer' AND duration_min>0)),
  note TEXT,
  PRIMARY KEY (sale_product_id,employee_id,rate_type),
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id),
  FOREIGN KEY (business_id,employee_id) REFERENCES employee(business_id,id)
);

-- Match the minor-unit value previously returned by the API for each sale.
INSERT INTO sale_product_commission_new (
  business_id,branch_id,sale_product_id,employee_id,rate_type,rate_minor,duration_min,note
)
SELECT c.business_id,c.branch_id,c.sale_product_id,c.employee_id,c.rate_type,
  CAST(ROUND(c.rate * CASE WHEN s.currency='USD' THEN 100 ELSE 1 END) AS INTEGER),
  c.duration_min,c.note
FROM sale_product_commission c
JOIN sale_products l ON l.id=c.sale_product_id
JOIN sales s ON s.id=l.sale_id;

DROP TABLE sale_product_commission;
ALTER TABLE sale_product_commission_new RENAME TO sale_product_commission;

CREATE INDEX sale_product_commission_by_employee ON sale_product_commission(business_id,employee_id);

CREATE TRIGGER sale_product_commission_scope_insert BEFORE INSERT ON sale_product_commission
WHEN NOT EXISTS (
  SELECT 1 FROM sale_products line JOIN sales sale ON sale.id=line.sale_id
  WHERE line.id=NEW.sale_product_id AND sale.business_id=NEW.business_id AND sale.branch_id=NEW.branch_id
)
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER sale_product_commission_scope_update
BEFORE UPDATE OF business_id,branch_id,sale_product_id ON sale_product_commission
WHEN NOT EXISTS (
  SELECT 1 FROM sale_products line JOIN sales sale ON sale.id=line.sale_id
  WHERE line.id=NEW.sale_product_id AND sale.business_id=NEW.business_id AND sale.branch_id=NEW.branch_id
)
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;
