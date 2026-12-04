ALTER TABLE businesses ADD COLUMN employee_settings_json TEXT NOT NULL
  DEFAULT '{"positions":[],"departments":[],"employmentTypes":[],"separationReasons":[]}'
  CHECK (json_valid(employee_settings_json) AND json_type(employee_settings_json) = 'object');

CREATE TABLE employee (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  employee_code TEXT NOT NULL COLLATE NOCASE CHECK (length(trim(employee_code)) > 0),
  employee_name TEXT NOT NULL CHECK (length(trim(employee_name)) > 0),
  primary_branch_id TEXT NOT NULL,
  date_of_birth TEXT,
  gender TEXT,
  photo_id TEXT,
  phone_number_1 TEXT,
  phone_number_2 TEXT,
  email_address TEXT,
  address TEXT,
  department_id TEXT,
  position_id TEXT,
  employment_type_id TEXT,
  reports_to_employee_id TEXT CHECK (reports_to_employee_id <> id),
  join_date TEXT,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','inactive','separated')),
  separation_date TEXT,
  separation_reason_id TEXT,
  separation_note TEXT,
  emergency_contacts_json TEXT NOT NULL DEFAULT '[]'
    CHECK (json_valid(emergency_contacts_json) AND json_type(emergency_contacts_json) = 'array'),
  note TEXT,
  basic_salary INTEGER,
  revision TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK ((status = 'separated' AND separation_date IS NOT NULL)
    OR (status <> 'separated' AND separation_date IS NULL AND separation_reason_id IS NULL AND separation_note IS NULL)),
  CHECK (separation_date IS NULL OR join_date IS NULL OR separation_date >= join_date),
  UNIQUE (business_id,id),
  UNIQUE (business_id,employee_code),
  FOREIGN KEY (business_id,reports_to_employee_id) REFERENCES employee(business_id,id),
  FOREIGN KEY (business_id,id,primary_branch_id)
    REFERENCES employee_branches(business_id,employee_id,branch_id) DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE employee_branches (
  business_id TEXT NOT NULL,
  employee_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  PRIMARY KEY (business_id,employee_id,branch_id),
  FOREIGN KEY (business_id,employee_id) REFERENCES employee(business_id,id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id)
);

CREATE INDEX employee_directory ON employee(business_id,employee_name COLLATE NOCASE,id);
CREATE INDEX employee_assignments_by_branch ON employee_branches(business_id,branch_id,employee_id);
CREATE INDEX employee_reports_to ON employee(business_id,reports_to_employee_id);
