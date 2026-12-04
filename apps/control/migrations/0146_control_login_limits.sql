-- Independent Control login buckets; POS login retains its existing limits.
CREATE TABLE auth_login_limits (
  bucket TEXT PRIMARY KEY NOT NULL,
  window_start INTEGER NOT NULL,
  attempts INTEGER NOT NULL CHECK (attempts BETWEEN 1 AND 201)
);
CREATE INDEX idx_auth_login_limits_expiry ON auth_login_limits(window_start);
