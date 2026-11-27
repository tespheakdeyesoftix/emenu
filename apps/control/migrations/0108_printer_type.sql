-- Preserve printer IDs and grouping while adding type-specific validation.
CREATE TABLE printers_with_type (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  printer_name TEXT NOT NULL CHECK (length(trim(printer_name)) BETWEEN 1 AND 120),
  printer_type TEXT NOT NULL DEFAULT 'Receipt Printer'
    CHECK (printer_type IN ('Receipt Printer', 'KOT Printer')),
  group_item_by TEXT NOT NULL DEFAULT 'Order'
    CHECK (group_item_by IN ('None', 'Order', 'Line Item', 'Quantity')),
  CHECK (printer_type = 'Receipt Printer' OR group_item_by <> 'None')
);

INSERT INTO printers_with_type (id, business_id, printer_name, printer_type, group_item_by)
SELECT id, business_id, printer_name, 'Receipt Printer', group_item_by FROM printers;

DROP TABLE printers;
ALTER TABLE printers_with_type RENAME TO printers;
CREATE INDEX idx_printers_business_name ON printers(business_id, printer_name COLLATE NOCASE, id);
