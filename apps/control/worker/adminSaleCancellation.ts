import { isPendingSaleStatus, pendingSaleStatuses } from "../../../shared/pendingSales";
import { AdminSaleCommand } from "./adminSaleCommand";
import type { AdminSaleRow } from "./adminSaleContext";
import { conflict, integer, invalid, optionalText, respond, sql, type PosContext } from "./posApiCore";
import { requirePosPermission } from "./posPermissions";

export function canCancelAdminSale(
  sale: { created_source: string; status: string; reverses_sale_id: string | null },
  hasPayments: boolean,
) {
  return sale.created_source === "admin" && isPendingSaleStatus(sale.status)
    && !sale.reverses_sale_id && !hasPayments;
}

export async function cancelAdminSale(
  request: Request,
  context: PosContext,
  sale: AdminSaleRow,
  body: Record<string, unknown>,
) {
  requirePosPermission(context, "allow_void_bill");
  if (Object.keys(body).some((key) => key !== "reason" && key !== "revision"))
    invalid("Unsupported sale cancellation field");
  const revision = integer(body.revision, "revision", 1);
  const reason = optionalText(body.reason, "cancellation reason") ?? "Cancelled in Control";
  const command = await AdminSaleCommand.read(request, context, body);
  const result = { id: sale.id, status: "cancelled" };
  if (await command.replay()) return respond(result);

  const { db, identity, now } = context;
  const hasPayments = Boolean(await sql(
    db, "SELECT 1 FROM active_sale_payments WHERE sale_id=? LIMIT 1", sale.id,
  ).first());
  if (!canCancelAdminSale(sale, hasPayments))
    conflict("Only unpaid pending sales created in Control can be cancelled here.", "SALE_NOT_CANCELLABLE");
  if (revision !== sale.revision)
    conflict("The sale changed. Refresh it before cancelling.", "BILL_CHANGED");

  const guard = {
    query: `EXISTS(SELECT 1 FROM sales s WHERE s.id=? AND s.business_id=? AND s.branch_id=?
      AND s.revision=? AND s.created_source='admin' AND s.reverses_sale_id IS NULL
      AND s.status IN (${pendingSaleStatuses.map(() => "?").join(",")})
      AND NOT EXISTS(SELECT 1 FROM active_sale_payments p WHERE p.sale_id=s.id))`,
    params: [sale.id, identity.business_id, sale.branch_id, revision, ...pendingSaleStatuses],
  };
  const writes = [sql(
    db, "UPDATE sales SET status='cancelled',revision=revision+1,reason=?,updated_at=?,updated_by=? WHERE id=? AND business_id=? AND branch_id=?",
    reason, now, identity.user_id, sale.id, identity.business_id, sale.branch_id,
  )];
  if (sale.shift_id) {
    writes.push(sql(
      db, "UPDATE cashier_shifts SET activity_revision=activity_revision+1 WHERE id=? AND business_id=? AND branch_id=?",
      sale.shift_id, identity.business_id, sale.branch_id,
    ));
  }
  await command.commit(200, guard, writes, sale.id);
  return respond(result);
}
