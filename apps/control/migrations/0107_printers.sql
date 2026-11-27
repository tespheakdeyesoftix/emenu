CREATE TABLE printers (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  printer_name TEXT NOT NULL CHECK (length(trim(printer_name)) BETWEEN 1 AND 120),
  group_item_by TEXT NOT NULL DEFAULT 'Order'
    CHECK (group_item_by IN ('Order', 'Line Item', 'Quantity'))
);

CREATE INDEX idx_printers_business_name ON printers(business_id, printer_name COLLATE NOCASE, id);
