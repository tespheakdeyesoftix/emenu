ALTER TABLE branches ADD COLUMN attendance_settings_json TEXT NOT NULL DEFAULT '{"shifts":[]}'
  CHECK (json_valid(attendance_settings_json) AND json_type(attendance_settings_json) = 'object');
ALTER TABLE businesses ADD COLUMN attendance_revision INTEGER NOT NULL DEFAULT 0;

CREATE TABLE attendance (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  work_date TEXT NOT NULL,
  day_off INTEGER NOT NULL CHECK (day_off IN (0,1)),
  check_in_time TEXT,
  check_out_time TEXT,
  is_late_check_in INTEGER CHECK (is_late_check_in IN (0,1)),
  is_early_check_out INTEGER CHECK (is_early_check_out IN (0,1)),
  note TEXT,
  revision TEXT NOT NULL,
  created_by_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  updated_by_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE (business_id, id),
  UNIQUE (business_id, employee_id, branch_id, work_date),
  FOREIGN KEY (business_id, employee_id) REFERENCES employee(business_id, id),
  FOREIGN KEY (business_id, branch_id) REFERENCES branches(business_id, id)
);
CREATE INDEX attendance_by_branch_day ON attendance(business_id,branch_id,work_date,employee_id);

CREATE TABLE attendance_shift (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  attendance_id TEXT NOT NULL,
  shift_id TEXT NOT NULL,
  shift_name TEXT NOT NULL,
  scheduled_start_at TEXT NOT NULL,
  scheduled_end_at TEXT NOT NULL CHECK (scheduled_end_at > scheduled_start_at),
  status TEXT NOT NULL CHECK (status IN ('present','absent')),
  is_recorded INTEGER NOT NULL DEFAULT 1 CHECK (is_recorded IN (0,1)),
  note TEXT,
  UNIQUE (business_id, attendance_id, id),
  UNIQUE (attendance_id, shift_id),
  FOREIGN KEY (business_id, attendance_id) REFERENCES attendance(business_id, id) ON DELETE CASCADE
);

CREATE TABLE attendance_log (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL,
  attendance_id TEXT NOT NULL,
  attendance_shift_id TEXT NOT NULL,
  event_type TEXT NOT NULL CHECK (event_type IN ('check_in','check_out','void')),
  occurred_at TEXT,
  recorded_by_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  correction_of_id TEXT UNIQUE CHECK (correction_of_id <> id),
  note TEXT,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK ((event_type = 'void' AND occurred_at IS NULL AND correction_of_id IS NOT NULL)
    OR (event_type <> 'void' AND occurred_at IS NOT NULL)),
  UNIQUE (business_id, attendance_id, attendance_shift_id, id),
  FOREIGN KEY (business_id, attendance_id, attendance_shift_id)
    REFERENCES attendance_shift(business_id, attendance_id, id) ON DELETE CASCADE,
  FOREIGN KEY (business_id, attendance_id, attendance_shift_id, correction_of_id)
    REFERENCES attendance_log(business_id, attendance_id, attendance_shift_id, id)
);
CREATE INDEX attendance_log_by_day ON attendance_log(business_id,attendance_id,attendance_shift_id);

CREATE TABLE leave_request (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL,
  scope TEXT NOT NULL CHECK (scope IN ('full_day','shift')),
  from_date TEXT NOT NULL,
  to_date TEXT NOT NULL CHECK (to_date >= from_date),
  shift_id TEXT,
  shift_name TEXT,
  leave_type_id TEXT,
  reason TEXT,
  status TEXT NOT NULL CHECK (status IN ('pending','approved','rejected','cancelled')),
  requested_by_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  reviewed_by_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  reviewed_at TEXT,
  review_note TEXT,
  cancelled_by_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  cancelled_at TEXT,
  cancellation_note TEXT,
  revision TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CHECK ((scope = 'full_day' AND shift_id IS NULL AND shift_name IS NULL)
    OR (scope = 'shift' AND shift_id IS NOT NULL AND shift_name IS NOT NULL AND from_date = to_date)),
  UNIQUE (business_id, id),
  FOREIGN KEY (business_id, employee_id) REFERENCES employee(business_id, id)
);
CREATE INDEX leave_request_by_employee ON leave_request(business_id,employee_id,status,from_date,to_date);

CREATE TABLE leave_request_branches (
  business_id TEXT NOT NULL,
  leave_request_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  PRIMARY KEY (business_id,leave_request_id,branch_id),
  FOREIGN KEY (business_id,leave_request_id) REFERENCES leave_request(business_id,id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id)
);
CREATE INDEX leave_request_by_branch ON leave_request_branches(business_id,branch_id,leave_request_id);
