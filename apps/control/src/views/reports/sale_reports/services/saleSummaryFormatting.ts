import type { SaleSummaryChartRow } from "../../../../../../../shared/saleSummaryChart";
import { formatBusinessDate } from "../../../../utils/salesTable";

export function formatSaleSummaryGroup(label: string, group: string) {
  if (group === "date" || group === "week") return formatBusinessDate(label);
  if (group === "month") return label.replace(/^(\d{4})-(\d{2})$/, "$2/$1");
  return label;
}

// Format presentation copies only: ISO keys remain intact for grouping and sorting.
export function formatSaleSummaryChartRows(
  rows: SaleSummaryChartRow[],
  interval: string,
): SaleSummaryChartRow[] {
  return rows.map((row) => ({
    ...row,
    label: formatSaleSummaryGroup(row.label, interval),
    period: row.period.replace(/\b\d{4}-\d{2}-\d{2}\b/g, formatBusinessDate),
  }));
}

export function formatSaleSummaryDatedName(name: string) {
  return name.replace(/^\d{4}-\d{2}-\d{2}(?=\s*·|$)/, formatBusinessDate);
}
