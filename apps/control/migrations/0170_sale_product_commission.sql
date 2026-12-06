CREATE TABLE sale_product_commission (
  business_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  sale_product_id TEXT NOT NULL REFERENCES sale_products(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL,
  rate_type TEXT NOT NULL CHECK (rate_type IN ('standard_rate','ot_rate')),
  rate INTEGER NOT NULL CHECK (typeof(rate)='integer' AND rate>=0),
  note TEXT,
  PRIMARY KEY (sale_product_id,employee_id,rate_type),
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id),
  FOREIGN KEY (business_id,employee_id) REFERENCES employee(business_id,id)
);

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
