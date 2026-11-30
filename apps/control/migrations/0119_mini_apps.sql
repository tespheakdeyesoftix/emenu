CREATE TABLE mini_apps (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  adapter TEXT NOT NULL CHECK(adapter IN ('bookings','dashboard')),
  entry_url TEXT NOT NULL,
  origin TEXT NOT NULL UNIQUE,
  enabled INTEGER NOT NULL DEFAULT 0 CHECK(enabled IN (0,1)),
  display_order INTEGER NOT NULL DEFAULT 0,
  revision INTEGER NOT NULL DEFAULT 1,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE branch_mini_apps (
  business_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  app_id TEXT NOT NULL REFERENCES mini_apps(id) ON DELETE CASCADE,
  enabled INTEGER NOT NULL DEFAULT 0 CHECK(enabled IN (0,1)),
  revision INTEGER NOT NULL DEFAULT 1,
  PRIMARY KEY(business_id,branch_id,app_id),
  FOREIGN KEY(business_id,branch_id) REFERENCES branches(business_id,id) ON DELETE CASCADE
);
CREATE TABLE mini_app_launch_codes (
  token_hash TEXT PRIMARY KEY NOT NULL,
  parent_token_hash TEXT NOT NULL REFERENCES pos_sessions(token_hash) ON DELETE CASCADE,
  business_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  app_id TEXT NOT NULL REFERENCES mini_apps(id) ON DELETE CASCADE,
  app_revision INTEGER NOT NULL,
  grant_revision INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  FOREIGN KEY(business_id,branch_id,app_id) REFERENCES branch_mini_apps(business_id,branch_id,app_id) ON DELETE CASCADE
);
CREATE TABLE mini_app_sessions (
  token_hash TEXT PRIMARY KEY NOT NULL,
  parent_token_hash TEXT NOT NULL REFERENCES pos_sessions(token_hash) ON DELETE CASCADE,
  business_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  app_id TEXT NOT NULL REFERENCES mini_apps(id) ON DELETE CASCADE,
  app_revision INTEGER NOT NULL,
  grant_revision INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  FOREIGN KEY(business_id,branch_id,app_id) REFERENCES branch_mini_apps(business_id,branch_id,app_id) ON DELETE CASCADE
);
CREATE INDEX mini_app_code_expiry ON mini_app_launch_codes(expires_at);
CREATE INDEX mini_app_session_expiry ON mini_app_sessions(expires_at);
CREATE INDEX mini_app_session_parent ON mini_app_sessions(parent_token_hash);
INSERT INTO mini_apps(id,name,description,adapter,entry_url,origin,display_order) VALUES
('bookings','Bookings','Manage branch reservations and table assignments.','bookings','http://localhost:5177/bookings','http://localhost:5177',0),
('dashboard','Dashboard','View cloud-synced sales for this branch.','dashboard','http://localhost:5178/dashboard','http://localhost:5178',1);
