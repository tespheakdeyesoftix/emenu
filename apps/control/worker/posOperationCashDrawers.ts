import { sql } from "./posApiCore";
import { expectedCounts } from "./posApiShifts";
import type {
  OperationCashDrawer,
  OperationCashMovement,
  OperationCount,
  OperationKind,
} from "../../../shared/posOperations";

type Shift = {
  id: string;
  document_number: string | null;
  profile_name: string;
  closed_at: string | null;
};
type DrawerBalance = OperationCount & {
  payment_kind: string;
  opening_minor: number;
  sales_minor: number;
  cash_in_minor: number;
  cash_out_minor: number;
};

export async function operationCashDrawers(
  db: D1Database,
  businessId: string,
  kind: OperationKind,
  id: string,
) {
  const scope = kind === "working-days" ? "h.working_day_id" : "h.id";
  const [shifts, counts, movements] = await db.batch([
    sql(
      db,
      `SELECT h.id,h.document_number,h.closed_at,p.name AS profile_name FROM cashier_shifts h
      JOIN pos_profiles p ON p.id=h.profile_id AND p.business_id=h.business_id
      WHERE h.business_id=? AND ${scope}=? ORDER BY h.opened_at,h.id`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT c.* FROM cashier_shift_closing_counts c JOIN cashier_shifts h ON h.id=c.shift_id
      WHERE h.business_id=? AND ${scope}=? ORDER BY h.opened_at,h.id,c.payment_type_id,c.currency`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT f.id,f.shift_id,h.document_number AS shift_number,p.name AS profile_name,
      (SELECT json_extract(t.value,'$.name') FROM json_each(h.payment_types_json) t
        WHERE json_extract(t.value,'$.id')=f.payment_type_id LIMIT 1) AS payment_type_name,
      f.currency,f.kind,f.amount_minor,f.created_at,f.reason
      FROM cash_floats f JOIN cashier_shifts h ON h.id=f.shift_id
      JOIN pos_profiles p ON p.id=h.profile_id AND p.business_id=h.business_id
      WHERE h.business_id=? AND ${scope}=? AND EXISTS (SELECT 1 FROM json_each(h.payment_types_json) t
        WHERE json_extract(t.value,'$.id')=f.payment_type_id AND json_extract(t.value,'$.kind')='cash')
      ORDER BY f.created_at,f.id`,
      businessId,
      id,
    ),
  ]);
  const periods = shifts.results as Shift[];
  const balances = periods.length
    ? await db.batch<DrawerBalance>(
        periods.map((shift) => expectedCounts(db, shift.id)),
      )
    : [];
  const closing = counts.results as (OperationCount & { shift_id: string })[];
  const drawers: OperationCashDrawer[] = [];
  periods.forEach((shift, index) => {
    for (const balance of balances[index].results.filter(
      (row) => row.payment_kind === "cash",
    )) {
      const saved = shift.closed_at
        ? closing.find(
            (count) =>
              count.shift_id === shift.id &&
              count.payment_type_id === balance.payment_type_id &&
              count.currency === balance.currency,
          )
        : undefined;
      const expected = saved?.expected_minor ?? balance.expected_minor;
      drawers.push({
        shift_id: shift.id,
        shift_number: shift.document_number,
        profile_name: shift.profile_name,
        payment_type_id: balance.payment_type_id,
        payment_type_name:
          saved?.payment_type_name ?? balance.payment_type_name,
        currency: balance.currency,
        opening_minor: balance.opening_minor,
        // A closed drawer uses its saved reconciliation, even if the bill ledger later changes.
        sales_minor: saved
          ? expected -
            balance.opening_minor -
            balance.cash_in_minor +
            balance.cash_out_minor
          : balance.sales_minor,
        cash_in_minor: balance.cash_in_minor,
        cash_out_minor: balance.cash_out_minor,
        expected_minor: expected,
        declared_minor: saved?.declared_minor ?? null,
        variance_minor: saved?.variance_minor ?? null,
        note: saved?.note ?? null,
      });
    }
  });
  return {
    cash_drawers: drawers,
    cash_movements: movements.results as OperationCashMovement[],
  };
}
