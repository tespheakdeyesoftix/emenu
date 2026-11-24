ALTER TABLE sales ADD COLUMN bill_discount_json TEXT
  CHECK (bill_discount_json IS NULL OR json_valid(bill_discount_json));
