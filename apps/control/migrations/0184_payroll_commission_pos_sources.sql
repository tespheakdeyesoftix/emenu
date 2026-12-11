ALTER TABLE payroll_payslip_line ADD COLUMN commission_refs_json TEXT NOT NULL DEFAULT '[]'
  CHECK (json_valid(commission_refs_json) AND json_type(commission_refs_json)='array');

UPDATE payroll_payslip_line AS total SET commission_refs_json=(
  SELECT json_group_array(json_object(
    'id',d.id,'sourceKey',CASE WHEN d.source='pos' THEN d.source_key END,
    'saleLineId',d.sale_line_id,'saleId',d.sale_id,'earningBranchId',d.earning_branch_id,
    'originalMinor',d.original_minor,'originalCurrency',d.original_currency,'exchangeRate',d.exchange_rate,
    'amountMinor',CASE WHEN d.is_reduction=1 THEN -d.amount_minor ELSE d.amount_minor END,'reason',d.reason
  ) ORDER BY d.updated_at,d.id)
  FROM payroll_commission_detail d WHERE d.business_id=total.business_id AND d.payslip_id=total.payslip_id
    AND d.component_code=total.component_code
) WHERE total.source='commission_total';

DROP TABLE payroll_commission_detail;
