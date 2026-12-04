-- Remember a table's appearance when it has no placement or moves to another group.
ALTER TABLE restaurant_tables ADD COLUMN layout_appearance TEXT
  CHECK(layout_appearance IS NULL OR json_valid(layout_appearance));

CREATE INDEX idx_pos_table_sale_references ON sales(business_id,table_id) WHERE table_id IS NOT NULL;
CREATE INDEX idx_pos_table_booking_references ON bookings(business_id,table_id) WHERE table_id IS NOT NULL;

