-- Business-date reporting includes originals and reversal documents across registers.
CREATE INDEX IF NOT EXISTS idx_pos_dashboard_sales ON sales(business_id,business_date,id);
CREATE INDEX IF NOT EXISTS idx_pos_dashboard_open_shifts ON cashier_shifts(business_id,branch_id,profile_id)
  WHERE closed_at IS NULL;
