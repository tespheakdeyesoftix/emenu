import type {
  AdminTablePlan,
  TablePlanLayout,
  TablePlanPlacement,
  TablePlanTable,
  TablePlanAmount,
} from "../../../../../shared/adminTablePlan";

export function tableAmounts(table: TablePlanTable): TablePlanAmount[] {
  const amounts = new Map<"USD" | "KHR", number>();
  for (const sale of table.sales)
    amounts.set(
      sale.currency,
      (amounts.get(sale.currency) || 0) + (sale.balance_minor ?? sale.total_minor + sale.tip_minor),
    );
  return [...amounts].map(([currency, amount_minor]) => ({
    currency,
    amount_minor,
  }));
}
export function safeTableLayout(
  value: unknown,
  tables: ReadonlyArray<Pick<TablePlanTable, "id">>,
): TablePlanLayout | null {
  if (!value || typeof value !== "object") return null;
  const layout = value as TablePlanLayout;
  const finite = (n: unknown): n is number =>
    typeof n === "number" && Number.isFinite(n);
  if (
    layout.version !== 1 ||
    !layout.canvas ||
    !finite(layout.canvas.width) ||
    !finite(layout.canvas.height) ||
    layout.canvas.width <= 0 ||
    layout.canvas.height <= 0 ||
    layout.canvas.width > 10000 ||
    layout.canvas.height > 10000 ||
    !Array.isArray(layout.tables)
  )
    return null;
  const ids = new Set(tables.map((table) => table.id)),
    seen = new Set<string>();
  const placements = layout.tables.filter((p) => {
    if (
      !p ||
      !ids.has(p.table_id) ||
      seen.has(p.table_id) ||
      ![p.x, p.y, p.width, p.height].every(finite) ||
      p.x < 0 ||
      p.y < 0 ||
      p.width <= 0 ||
      p.height <= 0 ||
      p.x + p.width > layout.canvas.width ||
      p.y + p.height > layout.canvas.height ||
      !["rectangle", "rounded_rectangle", "circle", "oval"].includes(p.shape)
    )
      return false;
    seen.add(p.table_id);
    return true;
  });
  return { ...layout, tables: placements };
}
export function tablePlanSections(
  report: AdminTablePlan | null,
  query: string,
  status: string,
  groupId: string,
) {
  if (!report) return [];
  const needle = query.trim().toLocaleLowerCase();
  return report.groups
    .filter((group) => !groupId || group.id === groupId)
    .map((group) => {
      const allTables = report.tables.filter(
        (table) => table.group_id === group.id,
      );
      const tables = allTables.filter(
        (table) =>
          (!status ||
            (status === "occupied"
              ? table.status === "occupied" || table.status === "bill_requested"
              : table.status === status)) &&
          (!needle ||
            [
              table.code,
              table.label,
              group.name,
              group.branch_name,
              ...table.sales.flatMap((sale) => [
                sale.customer_name,
                sale.document_number || "",
                sale.profile_name,
              ]),
            ]
              .join(" ")
              .toLocaleLowerCase()
              .includes(needle)),
      );
      const layout = safeTableLayout(group.layout, allTables);
      const placements =
        layout?.tables.flatMap((placement) => {
          const table = tables.find((table) => table.id === placement.table_id);
          return table ? [{ placement, table }] : [];
        }) || [];
      const placedIds = new Set(placements.map((item) => item.table.id));
      return {
        ...group,
        tables,
        layout,
        placements,
        unplaced: tables.filter((table) => !placedIds.has(table.id)),
      };
    })
    .filter((group) => group.tables.length);
}
export function placementStyle(
  placement: TablePlanPlacement,
  layout: TablePlanLayout,
) {
  return {
    left: (placement.x / layout.canvas.width) * 100 + "%",
    top: (placement.y / layout.canvas.height) * 100 + "%",
    width: (placement.width / layout.canvas.width) * 100 + "%",
    height: (placement.height / layout.canvas.height) * 100 + "%",
    borderRadius:
      placement.shape === "circle" || placement.shape === "oval"
        ? "50%"
        : placement.shape === "rounded_rectangle"
          ? "16px"
          : "4px",
  };
}
