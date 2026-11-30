-- Extend printer types while preserving IDs, tenant ownership and KOT links.
-- Rebuild the child link table explicitly so dropping the old parent cannot
-- cascade-delete existing product assignments.
CREATE TABLE printers_with_label (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  printer_name TEXT NOT NULL CHECK (length(trim(printer_name)) BETWEEN 1 AND 120),
  printer_type TEXT NOT NULL DEFAULT 'Receipt Printer'
    CHECK (printer_type IN ('Receipt Printer', 'KOT Printer', 'Label Printer')),
  group_item_by TEXT NOT NULL DEFAULT 'Order'
    CHECK (group_item_by IN ('None', 'Order', 'Line Item', 'Quantity')),
  CHECK (printer_type <> 'KOT Printer' OR group_item_by <> 'None'),
  CHECK (printer_type <> 'Label Printer' OR group_item_by = 'Quantity')
);
INSERT INTO printers_with_label SELECT id,business_id,printer_name,printer_type,group_item_by FROM printers;
CREATE TABLE product_printers_label_backup AS SELECT business_id,product_id,printer_id FROM product_printers;
DROP TRIGGER product_printers_require_kot_insert;
DROP TRIGGER product_printers_require_kot_update;
DROP TRIGGER printers_keep_product_kot_type;
DROP TABLE product_printers;
DROP TABLE printers;
ALTER TABLE printers_with_label RENAME TO printers;
CREATE INDEX idx_printers_business_name ON printers(business_id,printer_name COLLATE NOCASE,id);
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
INSERT INTO product_printers SELECT business_id,product_id,printer_id FROM product_printers_label_backup;
DROP TABLE product_printers_label_backup;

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
