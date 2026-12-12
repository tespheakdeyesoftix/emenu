CREATE INDEX IF NOT EXISTS sale_commission_report_by_branch_date
  ON sales(business_id,branch_id,business_date,id)
  WHERE status='paid' AND reverses_sale_id IS NULL;
