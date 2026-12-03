ALTER TABLE sales ADD COLUMN document_series_id TEXT REFERENCES document_series(id) ON DELETE SET NULL;

-- Document numbers are intentionally non-unique. Match duplicates within a business.
CREATE INDEX idx_sales_document_duplicates ON sales(business_id,document_number COLLATE NOCASE,created_at DESC,id);

CREATE TRIGGER admin_sale_document_range_limit BEFORE INSERT ON pos_document_ranges
WHEN NEW.id LIKE 'admin-sale:%' AND NEW.last_value>999999999999
BEGIN
  SELECT RAISE(ABORT,'DOCUMENT_SERIES_EXHAUSTED');
END;
