CREATE TABLE pos_receipt_designs (
  profile_id TEXT PRIMARY KEY REFERENCES pos_profiles(id) ON DELETE CASCADE,
  revision INTEGER NOT NULL,
  templates_json TEXT NOT NULL CHECK(json_valid(templates_json))
);
