ALTER TABLE employee ADD COLUMN employee_log_json TEXT NOT NULL
  DEFAULT '{"basicSalaryChanges":[]}'
  CHECK (json_valid(employee_log_json) AND json_type(employee_log_json, '$.basicSalaryChanges') IS 'array');
