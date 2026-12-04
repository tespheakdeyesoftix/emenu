import { useListRecordNavigation } from "../../../composables/useListRecordNavigation";
import type { SaleRow, SalesPage } from "../../../utils/salesTable";

type SaleNavigationSource = Omit<
  Parameters<typeof useListRecordNavigation<SaleRow, SalesPage>>[0],
  "pageRows"
>;

export function useSaleNavigation(source: SaleNavigationSource) {
  const nav = useListRecordNavigation({
    ...source,
    pageRows: (result) => result.sales,
  });
  return {
    selectedSaleId: nav.selectedId,
    canPreviousSale: nav.canPrevious,
    canNextSale: nav.canNext,
    navigationLoading: nav.navigationLoading,
    navigationError: nav.navigationError,
    openSaleDetail: nav.open,
    closeSaleDetail: nav.close,
    previousSale: nav.previous,
    nextSale: nav.next,
  };
}
