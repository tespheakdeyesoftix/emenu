-- Credit is a transactionally maintained projection, never a manually edited total.
ALTER TABLE sale_payments ADD COLUMN payment_type_group TEXT
  CHECK (payment_type_group IS NULL OR payment_type_group IN ('Cash','Credit Card','Bank','QR Payment','Other','On Account','FOC'));

-- Historical rows have no group snapshot. Classify once from the current definition;
-- future definition changes must not reclassify already recorded payments.
UPDATE sale_payments SET payment_type_group=COALESCE(
  (SELECT t.payment_type_group FROM pos_payment_types t JOIN sales s ON s.id=sale_payments.sale_id
   WHERE t.id=sale_payments.payment_type_id AND t.business_id=s.business_id),
  CASE payment_kind WHEN 'cash' THEN 'Cash' WHEN 'card' THEN 'Credit Card' WHEN 'qr' THEN 'QR Payment' ELSE 'Other' END);
UPDATE sale_payments SET payment_type_group=(SELECT p.payment_type_group FROM sale_payments p WHERE p.id=sale_payments.reverses_payment_id)
  WHERE reverses_payment_id IS NOT NULL;

CREATE UNIQUE INDEX idx_credit_customer_tenant ON pos_customers(business_id,id);
CREATE INDEX idx_credit_customer_sales ON sales(business_id,customer_id,created_at DESC,id);
CREATE INDEX idx_credit_sale_payments ON sale_payments(sale_id,currency,payment_type_group,cancelled_at_revision);

CREATE TABLE customer_credit_balances (
  business_id TEXT NOT NULL,
  customer_id TEXT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('USD','KHR')),
  charged_minor INTEGER NOT NULL DEFAULT 0 CHECK (typeof(charged_minor)='integer'),
  repaid_minor INTEGER NOT NULL DEFAULT 0 CHECK (typeof(repaid_minor)='integer' AND repaid_minor>=0),
  balance_minor INTEGER GENERATED ALWAYS AS (charged_minor-repaid_minor) VIRTUAL,
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  PRIMARY KEY (business_id,customer_id,currency),
  FOREIGN KEY (business_id,customer_id) REFERENCES pos_customers(business_id,id) ON DELETE CASCADE
);

CREATE TABLE customer_repayments (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  customer_id TEXT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('USD','KHR')),
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 100000000000),
  payment_type_id TEXT NOT NULL,
  payment_type_name TEXT NOT NULL,
  payment_type_group TEXT NOT NULL CHECK (payment_type_group IN ('Cash','Credit Card','Bank','QR Payment','Other')),
  payment_date TEXT NOT NULL CHECK (length(payment_date)=10 AND date(payment_date)=payment_date),
  reference TEXT,
  note TEXT,
  status TEXT NOT NULL DEFAULT 'posted' CHECK (status IN ('posted','void')),
  created_at TEXT NOT NULL,
  created_by TEXT NOT NULL,
  voided_at TEXT,
  voided_by TEXT,
  void_reason TEXT,
  idempotency_key TEXT NOT NULL,
  request_hash TEXT NOT NULL,
  UNIQUE (business_id,idempotency_key),
  UNIQUE (business_id,customer_id,currency,id),
  CHECK ((status='posted' AND voided_at IS NULL AND voided_by IS NULL AND void_reason IS NULL)
     OR (status='void' AND voided_at IS NOT NULL AND voided_by IS NOT NULL AND length(trim(void_reason))>0)),
  FOREIGN KEY (business_id,customer_id) REFERENCES pos_customers(business_id,id) ON DELETE RESTRICT
);
CREATE INDEX idx_credit_repayments_customer ON customer_repayments(business_id,customer_id,created_at DESC,id);

CREATE TRIGGER credit_repayment_type_guard BEFORE INSERT ON customer_repayments BEGIN
  SELECT CASE WHEN NOT EXISTS (SELECT 1 FROM pos_payment_types t WHERE t.business_id=NEW.business_id AND t.id=NEW.payment_type_id
    AND (t.currency IS NULL OR t.currency=NEW.currency) AND t.payment_type_group=NEW.payment_type_group
    AND t.payment_type_group NOT IN ('On Account','FOC')) THEN RAISE(ABORT,'CUSTOMER_CREDIT_INVOICE_INVALID') END;
END;

CREATE TABLE customer_repayment_allocations (
  business_id TEXT NOT NULL,
  customer_id TEXT NOT NULL,
  currency TEXT NOT NULL CHECK (currency IN ('USD','KHR')),
  repayment_id TEXT NOT NULL,
  sale_id TEXT NOT NULL REFERENCES sales(id) ON DELETE RESTRICT,
  amount_minor INTEGER NOT NULL CHECK (typeof(amount_minor)='integer' AND amount_minor BETWEEN 1 AND 100000000000),
  PRIMARY KEY (repayment_id,sale_id),
  FOREIGN KEY (business_id,customer_id,currency,repayment_id)
    REFERENCES customer_repayments(business_id,customer_id,currency,id) ON DELETE CASCADE
);
CREATE INDEX idx_credit_allocations_invoice ON customer_repayment_allocations(sale_id,currency,repayment_id);

CREATE VIEW customer_credit_charges AS
  SELECT s.business_id,s.customer_id,p.currency,s.id AS sale_id,p.id AS payment_id,p.amount_minor
  FROM sales s JOIN sale_payments p ON p.sale_id=s.id
  WHERE s.status<>'cancelled' AND p.cancelled_at_revision IS NULL AND p.payment_type_group='On Account';

INSERT INTO customer_credit_balances(business_id,customer_id,currency,charged_minor)
  SELECT business_id,customer_id,currency,SUM(amount_minor) FROM customer_credit_charges
  WHERE EXISTS (SELECT 1 FROM pos_customers c WHERE c.business_id=customer_credit_charges.business_id AND c.id=customer_credit_charges.customer_id)
  GROUP BY business_id,customer_id,currency;

-- Snapshot at insertion works for admin, native API, offline imports and reversals.
CREATE TRIGGER credit_payment_group AFTER INSERT ON sale_payments WHEN NEW.payment_type_group IS NULL BEGIN
  UPDATE sale_payments SET payment_type_group=COALESCE(
    (SELECT payment_type_group FROM sale_payments WHERE id=NEW.reverses_payment_id),
    (SELECT t.payment_type_group FROM pos_payment_types t JOIN sales s ON s.id=NEW.sale_id
      WHERE t.id=NEW.payment_type_id AND t.business_id=s.business_id),
    CASE NEW.payment_kind WHEN 'cash' THEN 'Cash' WHEN 'card' THEN 'Credit Card' WHEN 'qr' THEN 'QR Payment' ELSE 'Other' END)
  WHERE id=NEW.id;
END;

CREATE TRIGGER credit_payment_insert AFTER INSERT ON sale_payments
WHEN NEW.payment_type_group='On Account' AND NEW.cancelled_at_revision IS NULL BEGIN
  INSERT INTO customer_credit_balances(business_id,customer_id,currency,charged_minor)
    SELECT s.business_id,s.customer_id,NEW.currency,NEW.amount_minor FROM sales s
    JOIN pos_customers c ON c.business_id=s.business_id AND c.id=s.customer_id
    WHERE s.id=NEW.sale_id AND s.status<>'cancelled'
    ON CONFLICT(business_id,customer_id,currency) DO UPDATE SET
      charged_minor=charged_minor+excluded.charged_minor,updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now');
END;
CREATE TRIGGER credit_payment_delete BEFORE DELETE ON sale_payments
WHEN OLD.payment_type_group='On Account' AND OLD.cancelled_at_revision IS NULL BEGIN
  UPDATE customer_credit_balances SET charged_minor=charged_minor-OLD.amount_minor,updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now')
    WHERE (business_id,customer_id)=(SELECT business_id,customer_id FROM sales WHERE id=OLD.sale_id AND status<>'cancelled') AND currency=OLD.currency;
END;
CREATE TRIGGER credit_payment_update AFTER UPDATE OF sale_id,currency,amount_minor,cancelled_at_revision,payment_type_group ON sale_payments BEGIN
  UPDATE customer_credit_balances SET charged_minor=charged_minor-OLD.amount_minor,updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now')
    WHERE OLD.payment_type_group='On Account' AND OLD.cancelled_at_revision IS NULL
      AND (business_id,customer_id)=(SELECT business_id,customer_id FROM sales WHERE id=OLD.sale_id AND status<>'cancelled') AND currency=OLD.currency;
  INSERT INTO customer_credit_balances(business_id,customer_id,currency,charged_minor)
    SELECT s.business_id,s.customer_id,NEW.currency,NEW.amount_minor FROM sales s
    JOIN pos_customers c ON c.business_id=s.business_id AND c.id=s.customer_id
    WHERE s.id=NEW.sale_id AND s.status<>'cancelled' AND NEW.payment_type_group='On Account' AND NEW.cancelled_at_revision IS NULL
    ON CONFLICT(business_id,customer_id,currency) DO UPDATE SET
      charged_minor=charged_minor+excluded.charged_minor,updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now');
END;

CREATE TRIGGER credit_sale_update AFTER UPDATE OF business_id,customer_id,status ON sales
WHEN OLD.business_id IS NOT NEW.business_id OR OLD.customer_id IS NOT NEW.customer_id OR (OLD.status='cancelled')<>(NEW.status='cancelled') BEGIN
  UPDATE customer_credit_balances SET charged_minor=charged_minor-COALESCE((SELECT SUM(p.amount_minor) FROM sale_payments p
    WHERE p.sale_id=OLD.id AND p.currency=customer_credit_balances.currency AND p.payment_type_group='On Account' AND p.cancelled_at_revision IS NULL),0),
    updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now')
    WHERE business_id=OLD.business_id AND customer_id=OLD.customer_id AND OLD.status<>'cancelled';
  INSERT INTO customer_credit_balances(business_id,customer_id,currency,charged_minor)
    SELECT NEW.business_id,NEW.customer_id,p.currency,SUM(p.amount_minor) FROM sale_payments p
    WHERE p.sale_id=NEW.id AND p.payment_type_group='On Account' AND p.cancelled_at_revision IS NULL AND NEW.status<>'cancelled'
      AND EXISTS (SELECT 1 FROM pos_customers c WHERE c.business_id=NEW.business_id AND c.id=NEW.customer_id)
    GROUP BY p.currency
    ON CONFLICT(business_id,customer_id,currency) DO UPDATE SET
      charged_minor=charged_minor+excluded.charged_minor,updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now');
END;
-- Subtract before cascade deletes remove the parent needed by payment triggers.
CREATE TRIGGER credit_sale_delete BEFORE DELETE ON sales BEGIN
  UPDATE customer_credit_balances SET charged_minor=charged_minor-COALESCE((SELECT SUM(p.amount_minor) FROM sale_payments p
    WHERE p.sale_id=OLD.id AND p.currency=customer_credit_balances.currency AND p.payment_type_group='On Account' AND p.cancelled_at_revision IS NULL),0),
    updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now')
    WHERE business_id=OLD.business_id AND customer_id=OLD.customer_id AND OLD.status<>'cancelled';
END;

CREATE TRIGGER credit_allocation_guard BEFORE INSERT ON customer_repayment_allocations BEGIN
  SELECT CASE WHEN NOT EXISTS (
    SELECT 1 FROM customer_repayments r JOIN sales s ON s.business_id=r.business_id AND s.customer_id=r.customer_id
    WHERE r.id=NEW.repayment_id AND r.business_id=NEW.business_id AND r.customer_id=NEW.customer_id AND r.currency=NEW.currency AND r.status='posted'
      AND s.id=NEW.sale_id AND s.status<>'cancelled' AND s.reverses_sale_id IS NULL
      AND NOT EXISTS (SELECT 1 FROM sales reversal WHERE reversal.reverses_sale_id=s.id)
  ) THEN RAISE(ABORT,'CUSTOMER_CREDIT_INVOICE_INVALID') END;
  SELECT CASE WHEN NEW.amount_minor+COALESCE((SELECT SUM(a.amount_minor) FROM customer_repayment_allocations a
    JOIN customer_repayments r ON r.id=a.repayment_id AND r.status='posted'
    WHERE a.sale_id=NEW.sale_id AND a.currency=NEW.currency),0)>
    COALESCE((SELECT SUM(amount_minor) FROM customer_credit_charges WHERE sale_id=NEW.sale_id AND currency=NEW.currency),0)
    THEN RAISE(ABORT,'CUSTOMER_CREDIT_OVERPAYMENT') END;
  SELECT CASE WHEN NEW.amount_minor+COALESCE((SELECT SUM(amount_minor) FROM customer_repayment_allocations WHERE repayment_id=NEW.repayment_id),0)>
    (SELECT amount_minor FROM customer_repayments WHERE id=NEW.repayment_id)
    THEN RAISE(ABORT,'CUSTOMER_CREDIT_OVERPAYMENT') END;
END;
CREATE TRIGGER credit_allocation_immutable BEFORE UPDATE ON customer_repayment_allocations BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_IMMUTABLE');
END;
CREATE TRIGGER credit_allocation_insert AFTER INSERT ON customer_repayment_allocations BEGIN
  INSERT INTO customer_credit_balances(business_id,customer_id,currency,repaid_minor)
    VALUES (NEW.business_id,NEW.customer_id,NEW.currency,NEW.amount_minor)
    ON CONFLICT(business_id,customer_id,currency) DO UPDATE SET
      repaid_minor=repaid_minor+NEW.amount_minor,updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now');
END;
CREATE TRIGGER credit_allocation_delete BEFORE DELETE ON customer_repayment_allocations BEGIN
  UPDATE customer_credit_balances SET repaid_minor=repaid_minor-OLD.amount_minor,updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now')
    WHERE business_id=OLD.business_id AND customer_id=OLD.customer_id AND currency=OLD.currency
      AND EXISTS (SELECT 1 FROM customer_repayments WHERE id=OLD.repayment_id AND status='posted');
END;
CREATE TRIGGER credit_repayment_void AFTER UPDATE OF status ON customer_repayments WHEN OLD.status='posted' AND NEW.status='void' BEGIN
  UPDATE customer_credit_balances SET repaid_minor=repaid_minor-COALESCE((SELECT SUM(amount_minor) FROM customer_repayment_allocations WHERE repayment_id=NEW.id),0),
    updated_at=strftime('%Y-%m-%dT%H:%M:%fZ','now')
    WHERE business_id=NEW.business_id AND customer_id=NEW.customer_id AND currency=NEW.currency;
END;
CREATE TRIGGER credit_repayment_immutable BEFORE UPDATE ON customer_repayments
WHEN OLD.status='void' OR NEW.id IS NOT OLD.id OR NEW.business_id IS NOT OLD.business_id OR NEW.customer_id IS NOT OLD.customer_id
  OR NEW.currency IS NOT OLD.currency OR NEW.amount_minor IS NOT OLD.amount_minor OR NEW.payment_type_id IS NOT OLD.payment_type_id
  OR NEW.payment_type_name IS NOT OLD.payment_type_name OR NEW.payment_type_group IS NOT OLD.payment_type_group
  OR NEW.payment_date IS NOT OLD.payment_date OR NEW.reference IS NOT OLD.reference OR NEW.note IS NOT OLD.note
  OR NEW.created_at IS NOT OLD.created_at OR NEW.created_by IS NOT OLD.created_by
  OR NEW.idempotency_key IS NOT OLD.idempotency_key OR NEW.request_hash IS NOT OLD.request_hash OR NEW.status<>'void' BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_IMMUTABLE');
END;

-- An allocated collection must be voided before changing its underlying debt.
CREATE TRIGGER credit_allocated_payment_update BEFORE UPDATE OF sale_id,currency,amount_minor,cancelled_at_revision,payment_type_group ON sale_payments
WHEN OLD.payment_type_group='On Account' AND OLD.cancelled_at_revision IS NULL AND
  (NEW.sale_id IS NOT OLD.sale_id OR NEW.currency IS NOT OLD.currency OR NEW.amount_minor IS NOT OLD.amount_minor
   OR NEW.cancelled_at_revision IS NOT OLD.cancelled_at_revision OR NEW.payment_type_group IS NOT OLD.payment_type_group)
  AND EXISTS (SELECT 1 FROM customer_repayment_allocations a JOIN customer_repayments r ON r.id=a.repayment_id
    WHERE a.sale_id=OLD.sale_id AND r.status='posted') BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_ALLOCATED');
END;
CREATE TRIGGER credit_allocated_payment_delete BEFORE DELETE ON sale_payments
WHEN OLD.payment_type_group='On Account' AND OLD.cancelled_at_revision IS NULL AND EXISTS (
  SELECT 1 FROM customer_repayment_allocations a JOIN customer_repayments r ON r.id=a.repayment_id WHERE a.sale_id=OLD.sale_id AND r.status='posted') BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_ALLOCATED');
END;
CREATE TRIGGER credit_allocated_sale_update BEFORE UPDATE OF business_id,customer_id,status,reverses_sale_id ON sales
WHEN (NEW.business_id IS NOT OLD.business_id OR NEW.customer_id IS NOT OLD.customer_id OR NEW.status<>OLD.status OR NEW.reverses_sale_id IS NOT OLD.reverses_sale_id)
  AND EXISTS (SELECT 1 FROM customer_repayment_allocations a JOIN customer_repayments r ON r.id=a.repayment_id WHERE a.sale_id=OLD.id AND r.status='posted') BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_ALLOCATED');
END;
CREATE TRIGGER credit_allocated_sale_reverse BEFORE INSERT ON sales
WHEN NEW.reverses_sale_id IS NOT NULL AND EXISTS (
  SELECT 1 FROM customer_repayment_allocations a JOIN customer_repayments r ON r.id=a.repayment_id WHERE a.sale_id=NEW.reverses_sale_id AND r.status='posted') BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_ALLOCATED');
END;
CREATE TRIGGER credit_customer_delete BEFORE DELETE ON pos_customers
WHEN EXISTS (SELECT 1 FROM customer_credit_balances WHERE business_id=OLD.business_id AND customer_id=OLD.id AND balance_minor<>0)
  OR EXISTS (SELECT 1 FROM customer_repayments WHERE business_id=OLD.business_id AND customer_id=OLD.id)
  OR EXISTS (SELECT 1 FROM sales WHERE business_id=OLD.business_id AND customer_id=OLD.id) BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_CUSTOMER_IN_USE');
END;
