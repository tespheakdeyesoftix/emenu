DROP TRIGGER product_printers_require_kot_insert;
DROP TRIGGER product_printers_require_kot_update;
DROP TRIGGER printers_keep_product_kot_type;

CREATE TRIGGER product_printers_require_kot_insert
BEFORE INSERT ON product_printers
WHEN NOT EXISTS (SELECT 1 FROM printers WHERE business_id=NEW.business_id
  AND id=NEW.printer_id AND printer_type IN ('KOT Printer','Label Printer'))
BEGIN SELECT RAISE(ABORT,'PRODUCT_PRINTER_REQUIRES_KOT'); END;

CREATE TRIGGER product_printers_require_kot_update
BEFORE UPDATE ON product_printers
WHEN NOT EXISTS (SELECT 1 FROM printers WHERE business_id=NEW.business_id
  AND id=NEW.printer_id AND printer_type IN ('KOT Printer','Label Printer'))
BEGIN SELECT RAISE(ABORT,'PRODUCT_PRINTER_REQUIRES_KOT'); END;

CREATE TRIGGER printers_keep_product_kot_type
BEFORE UPDATE OF printer_type ON printers
WHEN NEW.printer_type<>OLD.printer_type AND EXISTS (
  SELECT 1 FROM product_printers WHERE business_id=OLD.business_id AND printer_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'PRODUCT_PRINTER_REQUIRES_KOT'); END;
