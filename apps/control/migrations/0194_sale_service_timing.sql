ALTER TABLE sale_products ADD COLUMN service_duration_min INTEGER
  CHECK (service_duration_min IS NULL OR
    (typeof(service_duration_min)='integer' AND service_duration_min BETWEEN 1 AND 9007199254740991));

UPDATE sale_products AS line SET service_duration_min = (
  SELECT duration.value FROM sales AS sale, json_each(sale.receipt_json, '$.service_durations') AS duration
  WHERE sale.id=line.sale_id AND duration.key=line.line_key
    AND duration.type='integer' AND duration.value BETWEEN 1 AND 9007199254740991
)
WHERE line.line_key IS NOT NULL AND EXISTS (
  SELECT 1 FROM sales AS sale WHERE sale.id=line.sale_id
    AND json_type(sale.receipt_json, '$.service_durations')='object'
);

CREATE TABLE sale_service_timing (
  sale_product_id TEXT NOT NULL REFERENCES sale_products(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL,
  business_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  service_started_at TEXT NOT NULL,
  planned_duration_min INTEGER NOT NULL
    CHECK (typeof(planned_duration_min)='integer' AND planned_duration_min BETWEEN 1 AND 9007199254740991),
  service_completed_at TEXT CHECK (service_completed_at IS NULL OR service_completed_at >= service_started_at),
  PRIMARY KEY (sale_product_id, employee_id),
  FOREIGN KEY (business_id, branch_id) REFERENCES branches(business_id, id),
  FOREIGN KEY (business_id, employee_id) REFERENCES employee(business_id, id)
);
