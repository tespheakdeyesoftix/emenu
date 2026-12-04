-- The dashboard reviews reopen events by local timestamp, independently of the bill's business date.
CREATE INDEX idx_dashboard_reopen_date ON pos_sale_reopens(julianday(reopened_at), sale_id);
