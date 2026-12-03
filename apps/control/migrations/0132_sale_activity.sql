ALTER TABLE sales ADD COLUMN activity_json TEXT NOT NULL
  DEFAULT '{"attachments":[],"comments":[]}' CHECK (json_valid(activity_json));
