type SaleReference = { id: string; document_number?: string | null };

export function fullSaleReference(sale: SaleReference): string {
  return sale.document_number?.trim() || sale.id;
}

export function saleReferenceLabel(sale: SaleReference): string {
  const reference = fullSaleReference(sale);
  const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(reference);
  return !sale.document_number?.trim() || isUuid ? reference.slice(-8) : reference;
}
