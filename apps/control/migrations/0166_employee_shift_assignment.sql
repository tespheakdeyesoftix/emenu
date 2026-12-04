CREATE TABLE employee_shift_assignment (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  employee_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  shift_id TEXT NOT NULL,
  shift_name TEXT NOT NULL,
  weekdays_mask INTEGER NOT NULL CHECK (weekdays_mask BETWEEN 1 AND 127),
  effective_from TEXT NOT NULL,
  effective_to TEXT CHECK (effective_to >= effective_from),
  retired_on TEXT,
  revision TEXT NOT NULL,
  created_by_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  updated_by_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (business_id, employee_id) REFERENCES employee(business_id, id) ON DELETE CASCADE,
  FOREIGN KEY (business_id, branch_id) REFERENCES branches(business_id, id) ON DELETE CASCADE
);
CREATE INDEX employee_shift_assignment_branch_dates
  ON employee_shift_assignment(business_id, branch_id, effective_from, effective_to, employee_id);
CREATE INDEX employee_shift_assignment_employee
  ON employee_shift_assignment(business_id, employee_id, branch_id, shift_id, effective_from);
