import type { SaleDetail } from "./saleDetail";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../utils/salesTable";
export function invoiceInformation(
  detail: SaleDetail,
  t: (key: string) => string,
) {
  const sale = detail.sale,
    table = [sale.table_group_name, sale.table_label || sale.table_code]
      .filter(Boolean)
      .join(" · ");
  const rows = [
    { label: t("selling.customer"), value: sale.customer_name },
    {
      label: t("saleDetail.invoiceDate"),
      value: formatSaleTimestamp(
        sale.settled_at || sale.created_at,
        sale.timezone,
      ),
    },
    { label: t("sales.columns.branch"), value: sale.branch_name },
    {
      label: t("selling.businessDate"),
      value: formatBusinessDate(sale.business_date),
    },
  ];
  if (table) rows.push({ label: t("pages.orders.table"), value: table });
  rows.push({
    label: t("saleTypes.saleType"),
    value: [sale.sale_type_name, sale.delivery_company_name]
      .filter(Boolean)
      .join(" · "),
  });
  if (sale.settled_by_name || sale.created_by_name)
    rows.push({
      label: t(
        sale.settled_at ? "sales.columns.closedBy" : "sales.columns.createdBy",
      ),
      value: sale.settled_by_name || sale.created_by_name || "",
    });
  rows.push({ label: t("sales.columns.currency"), value: sale.currency });
  return rows;
}
