-- Capture the product option alongside the price so later edits and splits use the same terms.
ALTER TABLE sale_products ADD COLUMN allow_discount INTEGER NOT NULL DEFAULT 1
  CHECK (allow_discount IN (0, 1));

UPDATE sale_products SET allow_discount = 0
WHERE product_id IN (SELECT id FROM products WHERE allow_discount = 0);
