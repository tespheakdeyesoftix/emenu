-- Only a fresh password-verified owner activation can initiate an Admin Control handoff.
ALTER TABLE pos_sessions ADD COLUMN owner_activation INTEGER NOT NULL DEFAULT 0;
ALTER TABLE pos_sessions ADD COLUMN admin_code_hash TEXT;
ALTER TABLE pos_sessions ADD COLUMN admin_code_until INTEGER;
CREATE UNIQUE INDEX pos_setup_code ON pos_sessions(admin_code_hash) WHERE admin_code_hash IS NOT NULL;

CREATE TRIGGER revoke_setup_admin_session AFTER DELETE ON pos_sessions
WHEN OLD.owner_activation = 1
BEGIN
  DELETE FROM sessions WHERE id = 'pos_setup_' || OLD.token_hash;
END;
