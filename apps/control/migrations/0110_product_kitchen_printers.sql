ALTER TABLE products ADD COLUMN allow_send_to_kitchen INTEGER NOT NULL DEFAULT 0
  CHECK (allow_send_to_kitchen IN (0,1));

CREATE UNIQUE INDEX idx_printers_business_id ON printers(business_id,id);
CREATE TABLE product_printers (
  business_id TEXT NOT NULL,
  product_id TEXT NOT NULL,
  printer_id TEXT NOT NULL,
  PRIMARY KEY (business_id,product_id,printer_id),
  FOREIGN KEY (business_id,product_id) REFERENCES products(business_id,id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,printer_id) REFERENCES printers(business_id,id) ON DELETE CASCADE
);
CREATE INDEX idx_product_printers_printer ON product_printers(business_id,printer_id,product_id);

CREATE TRIGGER product_printers_require_kot_insert
BEFORE INSERT ON product_printers
WHEN NOT EXISTS (SELECT 1 FROM printers WHERE business_id=NEW.business_id
  AND id=NEW.printer_id AND printer_type='KOT Printer')
BEGIN SELECT RAISE(ABORT,'PRODUCT_PRINTER_REQUIRES_KOT'); END;

CREATE TRIGGER product_printers_require_kot_update
BEFORE UPDATE ON product_printers
WHEN NOT EXISTS (SELECT 1 FROM printers WHERE business_id=NEW.business_id
  AND id=NEW.printer_id AND printer_type='KOT Printer')
BEGIN SELECT RAISE(ABORT,'PRODUCT_PRINTER_REQUIRES_KOT'); END;

CREATE TRIGGER printers_keep_product_kot_type
BEFORE UPDATE OF printer_type ON printers
WHEN NEW.printer_type<>'KOT Printer' AND EXISTS (
  SELECT 1 FROM product_printers WHERE business_id=OLD.business_id AND printer_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'PRODUCT_PRINTER_REQUIRES_KOT'); END;
