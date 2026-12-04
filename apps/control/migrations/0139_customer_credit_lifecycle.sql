-- Preserve the existing directory delete behavior for customers without debt.
-- A complete business deletion still removes its financial records together.
DROP TRIGGER credit_customer_delete;
CREATE TRIGGER credit_customer_delete BEFORE DELETE ON pos_customers
WHEN EXISTS (SELECT 1 FROM businesses WHERE id=OLD.business_id) AND (
  EXISTS (SELECT 1 FROM customer_credit_balances WHERE business_id=OLD.business_id AND customer_id=OLD.id AND balance_minor<>0)
  OR EXISTS (SELECT 1 FROM customer_repayments WHERE business_id=OLD.business_id AND customer_id=OLD.id)
) BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_CUSTOMER_IN_USE');
END;
DROP TRIGGER IF EXISTS credit_business_delete;
CREATE TRIGGER credit_business_delete BEFORE DELETE ON businesses BEGIN
  DELETE FROM customer_repayment_allocations WHERE business_id=OLD.id;
  DELETE FROM customer_repayments WHERE business_id=OLD.id;
END;

-- Finalizing an already partially paid admin invoice does not change its debt.
-- Reopening/cancelling or moving allocated debt still requires voiding collections.
DROP TRIGGER credit_allocated_sale_update;
CREATE TRIGGER credit_allocated_sale_update BEFORE UPDATE OF business_id,customer_id,status,reverses_sale_id ON sales
WHEN (NEW.business_id IS NOT OLD.business_id OR NEW.customer_id IS NOT OLD.customer_id
  OR (NEW.status='cancelled' AND OLD.status<>'cancelled') OR (OLD.status='paid' AND NEW.status<>'paid')
  OR NEW.reverses_sale_id IS NOT OLD.reverses_sale_id)
  AND EXISTS (SELECT 1 FROM customer_repayment_allocations a JOIN customer_repayments r ON r.id=a.repayment_id
    WHERE a.sale_id=OLD.id AND r.status='posted') BEGIN
  SELECT RAISE(ABORT,'CUSTOMER_CREDIT_ALLOCATED');
END;
