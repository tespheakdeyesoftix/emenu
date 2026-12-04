ALTER TABLE memberships ADD COLUMN default_branch_id TEXT
  REFERENCES branches(id) ON DELETE SET NULL;

CREATE TRIGGER membership_default_branch_insert
BEFORE INSERT ON memberships
WHEN NEW.default_branch_id IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM branches WHERE id=NEW.default_branch_id AND business_id=NEW.business_id
)
BEGIN SELECT RAISE(ABORT,'DEFAULT_BRANCH_TENANT_MISMATCH'); END;

CREATE TRIGGER membership_default_branch_update
BEFORE UPDATE OF default_branch_id,business_id ON memberships
WHEN NEW.default_branch_id IS NOT NULL AND NOT EXISTS (
  SELECT 1 FROM branches WHERE id=NEW.default_branch_id AND business_id=NEW.business_id
)
BEGIN SELECT RAISE(ABORT,'DEFAULT_BRANCH_TENANT_MISMATCH'); END;
