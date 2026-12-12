import type { useAdminStore } from "../../../stores/admin";
import type { SaleDetail } from "../saleDetail";
import type { SaleDocumentDuplicates } from "../../../../../../shared/saleDocumentNumbers";
import type {
  SaleFormContext,
  SaleFormOptions,
  SaleFormQuote,
  SaleFormRecord,
  SaleProduct,
  SaleAssignmentEmployee,
} from "../saleForm";
export type SaleFormScope = { branchId: string; profileId: string };
function scopeQuery(scope: SaleFormScope) {
  return new URLSearchParams({
    branch_id: scope.branchId,
    ...(scope.profileId ? { profile_id: scope.profileId } : {}),
  });
}
export function saleFormApi(store: ReturnType<typeof useAdminStore>) {
  const base = "/api/admin/pos/sales";
  return {
    assignmentEmployees: (
      scope: SaleFormScope,
      query: string,
      signal: AbortSignal,
    ): Promise<{ employees: SaleAssignmentEmployee[] }> =>
      store.request(
        base +
          "/assignment-employees?" +
          new URLSearchParams({
            ...Object.fromEntries(scopeQuery(scope)),
            query: query.slice(0, 120),
          }),
        { signal },
      ),
    options: (signal: AbortSignal): Promise<SaleFormOptions> =>
      store.request(base + "/form-options", { signal }),
    context: (
      scope: SaleFormScope,
      signal: AbortSignal,
    ): Promise<SaleFormContext> =>
      store.request(base + "/form-context?" + scopeQuery(scope), { signal }),
    record: (id: string, signal: AbortSignal): Promise<SaleFormRecord> =>
      store.request(base + "/" + encodeURIComponent(id) + "/form", { signal }),
    detail: (id: string, signal: AbortSignal): Promise<SaleDetail> =>
      store.request(base + "/" + encodeURIComponent(id), { signal }),
    duplicateNumbers: (
      number: string,
      excludeId: string,
      signal: AbortSignal,
    ): Promise<SaleDocumentDuplicates> =>
      store.request(
        base +
          "/document-number-matches?" +
          new URLSearchParams({
            document_number: number,
            exclude_id: excludeId,
          }),
        { signal },
      ),
    products: (
      scope: SaleFormScope,
      query: string,
      signal: AbortSignal,
      productId?: string,
    ): Promise<{ products: SaleProduct[] }> =>
      store.request(
        base +
          "/products?" +
          new URLSearchParams({
            ...Object.fromEntries(scopeQuery(scope)),
            query,
            page_size: "25",
            ...(productId ? { product_id: productId } : {}),
          }),
        { signal },
      ),
    quote: (
      scope: SaleFormScope,
      body: object,
      signal: AbortSignal,
    ): Promise<SaleFormQuote> =>
      store.request(base + "/quote?" + scopeQuery(scope), {
        method: "POST",
        body: JSON.stringify(body),
        signal,
      }),
    save: (
      id: string | undefined,
      body: object,
      key: string,
    ): Promise<SaleFormRecord> =>
      store.request(base + (id ? "/" + encodeURIComponent(id) + "/form" : ""), {
        method: id ? "PATCH" : "POST",
        headers: { "Idempotency-Key": key },
        body: JSON.stringify(body),
      }),
  };
}
