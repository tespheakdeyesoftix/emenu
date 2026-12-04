ALTER TABLE memberships ADD COLUMN branch_access_restricted INTEGER NOT NULL DEFAULT 0
  CHECK (branch_access_restricted IN (0,1));

-- Existing accounts retain their current access until an owner assigns branches.
-- New Control clients always save an explicit, nonempty selection.
CREATE TABLE user_branch_grants (
  business_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  branch_id TEXT NOT NULL,
  PRIMARY KEY (business_id,user_id,branch_id),
  FOREIGN KEY (user_id,business_id) REFERENCES memberships(user_id,business_id) ON DELETE CASCADE,
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id) ON DELETE CASCADE
);
CREATE INDEX user_branch_grants_branch ON user_branch_grants(business_id,branch_id,user_id);
