import { conflict, sql } from "./posApiCore";
import { daySummary, shiftSummary } from "./posApiShiftReports";
import { businessRevenueGroups } from "./posRevenueGroups";
import { operationCashDrawers } from "./posOperationCashDrawers";
import {
  allocateDashboardNet,
  dashboardTaxes,
  type DashboardLine,
} from "./posDashboardMath";
import type {
  OperationCurrency,
  OperationKind,
  OperationRecord,
} from "../../../shared/posOperations";

type RevenueSale = {
  id: string;
  currency: OperationCurrency;
  subtotal_minor: number;
  discount_minor: number;
};

export async function operationSummaryReport(
  db: D1Database,
  businessId: string,
  role: string,
  kind: OperationKind,
  record: OperationRecord,
) {
  const column = kind === "working-days" ? "working_day_id" : "shift_id";
  const context = { db, now: new Date().toISOString(), identity: { role } };
  const fingerprint = async () => {
    const states = await db.batch([
      sql(
        db,
        `SELECT count(*) AS count,coalesce(sum(s.revision),0) AS revision,
    coalesce(sum(s.rowid),0) AS identities,max(s.updated_at) AS updated FROM sales s
    WHERE s.business_id=? AND (s.${column}=? OR (s.status='cancelled' AND s.branch_id=?
      ${kind === "cashier-shifts" ? "AND s.profile_id=?" : ""}
      AND julianday(s.updated_at)>=julianday(?) AND julianday(s.updated_at)<=julianday(?)))`,
        businessId,
        record.id,
        record.branch_id,
        ...(kind === "cashier-shifts" ? [record.profile_id] : []),
        record.opened_at,
        record.closed_at || context.now,
      ),
      sql(
        db,
        `SELECT count(*) AS shifts,coalesce(sum(h.activity_revision),0) AS revision,
        count(h.closed_at) AS closed FROM cashier_shifts h WHERE h.business_id=? AND h.${kind === "working-days" ? "working_day_id" : "id"}=?`,
        businessId,
        record.id,
      ),
    ]);
    return states.map((state) => state.results);
  };
  const before = JSON.stringify(await fingerprint());
  const [summary, sales, lines, profiles, revenue, drawers] = await Promise.all(
    [
      kind === "working-days"
        ? daySummary(context, record.id, true, true)
        : shiftSummary(context, record.id, true, true),
      sql(
        db,
        `SELECT s.id,s.currency,s.subtotal_minor,s.discount_minor FROM sales s
      WHERE s.business_id=? AND s.${column}=? AND s.status='paid' ORDER BY s.id`,
        businessId,
        record.id,
      ).all<RevenueSale>(),
      sql(
        db,
        `SELECT l.id,l.sale_id,l.line_number,l.product_id,l.product_name,l.portion_id,l.portion_name,
      l.category_id,l.category_name,l.revenue_group,l.quantity,l.subtotal_minor,l.discount_minor,l.allow_discount,l.discount_bps
      FROM sale_products l JOIN sales s ON s.id=l.sale_id
      WHERE s.business_id=? AND s.${column}=? AND s.status='paid' AND l.status<>'void'
      ORDER BY l.sale_id,l.line_number,l.id`,
        businessId,
        record.id,
      ).all<DashboardLine>(),
      sql(
        db,
        `SELECT DISTINCT p.name FROM pos_profiles p WHERE p.business_id=?1 AND (
      EXISTS (SELECT 1 FROM sales s WHERE s.business_id=?1 AND s.${column}=?2 AND s.profile_id=p.id)
      OR ${
        kind === "working-days"
          ? "EXISTS (SELECT 1 FROM cashier_shifts h WHERE h.business_id=?1 AND h.working_day_id=?2 AND h.profile_id=p.id)"
          : "p.id=?3"
      }) ORDER BY p.name`,
        businessId,
        record.id,
        ...(kind === "working-days" ? [] : [record.profile_id]),
      ).all<{ name: string }>(),
      businessRevenueGroups(db, businessId),
      operationCashDrawers(db, businessId, kind, record.id),
    ],
  );
  const bySale = new Map<string, DashboardLine[]>();
  for (const line of lines.results) {
    const group = bySale.get(line.sale_id) ?? [];
    group.push(line);
    bySale.set(line.sale_id, group);
  }
  const groups = new Map<
    string,
    {
      id: string;
      name: string;
      currency: OperationCurrency;
      amount_minor: number;
    }
  >();
  function addRevenue(id: string, currency: OperationCurrency, amount: number) {
    const key = currency + ":" + id;
    const group = groups.get(key) ?? {
      id,
      name:
        revenue.groups.find((group) => group.id === id)?.name ??
        (id.startsWith("__") ? "" : id),
      currency,
      amount_minor: 0,
    };
    group.amount_minor += amount;
    groups.set(key, group);
  }
  for (const sale of sales.results) {
    const items = bySale.get(sale.id) ?? [];
    const net = allocateDashboardNet(items, sale.discount_minor);
    items.forEach((item, index) =>
      addRevenue(
        item.revenue_group || "__unassigned",
        sale.currency,
        net[index],
      ),
    );
    // Preserve legacy header adjustments without assigning them to an invented item.
    const remainder =
      sale.subtotal_minor -
      sale.discount_minor -
      net.reduce((sum, amount) => sum + amount, 0);
    if (remainder || !items.length)
      addRevenue("__adjustment", sale.currency, remainder);
  }
  const taxes = new Map<
    string,
    {
      currency: OperationCurrency;
      name: string;
      rate: number | null;
      slot: number | null;
      amount_minor: number;
    }
  >();
  for (const taxSnapshot of summary.tax_rows) {
    const snapshot: Record<string, unknown> = taxSnapshot;
    const currency = snapshot.currency as OperationCurrency;
    const components = dashboardTaxes(
      {
        tax_minor: Number(snapshot.tax_minor),
        tax_1_amount: Number(snapshot.tax_1_amount),
        tax_2_amount: Number(snapshot.tax_2_amount),
        tax_3_amount: Number(snapshot.tax_3_amount),
        tax_rate_bps: Number(snapshot.tax_rate_bps),
        tax_rule_json: JSON.stringify(snapshot.tax_rule),
      },
      (amount) => amount,
    );
    for (const component of components) {
      const key = JSON.stringify([
        currency,
        component.name,
        component.rate,
        component.slot,
      ]);
      const row = taxes.get(key) ?? { currency, ...component, amount_minor: 0 };
      row.amount_minor += component.amount_minor;
      taxes.set(key, row);
    }
  }
  const bills = (summary.bill_rows ?? []).sort(
    (a, b) =>
      String(b.at)
        .replace(" ", "T")
        .localeCompare(String(a.at).replace(" ", "T")) ||
      String(a.id).localeCompare(String(b.id)),
  );
  if (before !== JSON.stringify(await fingerprint()))
    conflict(
      "Sales changed while the report was loading. Please try again.",
      "OPERATION_REPORT_CHANGED",
    );
  return {
    kind,
    record,
    profiles: profiles.results.map((profile) => profile.name),
    sales: summary.sales,
    taxes: [...taxes.values()],
    revenue_groups: [...groups.values()].sort(
      (a, b) =>
        a.currency.localeCompare(b.currency) ||
        a.name.localeCompare(b.name) ||
        a.id.localeCompare(b.id),
    ),
    payments: summary.payments,
    products: summary.product_rows ?? [],
    ...drawers,
    transactions: bills.filter(
      (bill) => bill.status === "paid" && !bill.reverses_sale_id,
    ),
    void_bills: bills.filter(
      (bill) => bill.status === "cancelled" || bill.reverses_sale_id,
    ),
  };
}
