export type SaleDocumentMatch = {
  id: string;
  document_number: string;
  branch_name: string;
  business_date: string;
  customer_name: string;
  status: string;
};
export type SaleDocumentDuplicates = {
  duplicate_sales: SaleDocumentMatch[];
  duplicate_count: number;
};
