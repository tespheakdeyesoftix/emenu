ALTER TABLE sales ADD COLUMN created_source TEXT NOT NULL DEFAULT 'pos'
  CHECK (created_source IN ('pos','admin'));

-- A successful Admin create command identifies backend-created sales, even
-- though origin can later change when Admin takes over a POS bill's payments.
UPDATE sales SET created_source='admin'
WHERE EXISTS (
  SELECT 1 FROM admin_sale_commands c
  WHERE c.business_id=sales.business_id AND c.response_status=201
    AND json_extract(c.response_json,'$.id')=sales.id
);

CREATE INDEX idx_sales_created_source ON sales(business_id,created_source,business_date,id);
CREATE TRIGGER sales_created_source_immutable
BEFORE UPDATE OF created_source ON sales
WHEN NEW.created_source<>OLD.created_source
BEGIN
  SELECT RAISE(ABORT,'SALE_CREATED_SOURCE_IMMUTABLE');
END;
