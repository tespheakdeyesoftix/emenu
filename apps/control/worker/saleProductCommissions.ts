import {
  commissionRateInMajor,
  commissionRateInMinor,
  posAssignableEmployeeSql,
  preserveCommissionDurations,
  readCommissions,
  saleProductCommissionsJson,
  type Commission,
} from "./saleCommissionStorage";
export { saleProductCommissionsJson } from "./saleCommissionStorage";
import { spaMassageBusinessType } from "../../../shared/businessTypes";
import { AdminSaleCommand } from "./adminSaleCommand";
import { adminSaleContext, type SaleAdmin } from "./adminSaleContext";
import { attendanceGrant } from "./attendanceAccess";
import type { Env } from "./index";
import {
  bodyOf,
  Command,
  conflict,
  integer,
  invalid,
  missing,
  PosError,
  respond,
  sql,
  type Guard,
  type PosContext,
  type PosDependencies,
} from "./posApiCore";

export const saleProductCommissionRoute =
  /^\/sales\/([a-zA-Z0-9_-]{1,80})\/products\/([a-zA-Z0-9_-]{1,80})\/commissions$/;

type CommissionLine = {
  sale_id: string;
  sale_product_id: string;
  business_id: string;
  branch_id: string;
  business_type: string;
  currency: string;
  revision: number;
  sale_status: string;
  line_status: string;
  reverses_sale_id: string | null;
  commissions_json: string;
};

type Scope = { businessId: string; profileId?: string; branchId?: string };
function lineQuery(scope: Scope, saleId: string, productId: string) {
  return {
    query: `SELECT s.id AS sale_id,l.id AS sale_product_id,s.business_id,s.branch_id,b.business_type,
      s.currency,s.revision,s.status AS sale_status,l.status AS line_status,s.reverses_sale_id,
      ${saleProductCommissionsJson("l.id")} AS commissions_json
    FROM sale_products l
    JOIN sales s ON s.id=l.sale_id
    JOIN businesses b ON b.id=s.business_id
    WHERE s.business_id=? AND s.id=? AND l.id=?
    ${scope.profileId ? "AND s.profile_id=? AND s.branch_id=? AND s.origin='pos'" : ""}`,
    params: [
      scope.businessId,
      saleId,
      productId,
      ...(scope.profileId ? [scope.profileId, scope.branchId] : []),
    ],
  };
}

async function readLine(db: D1Database, lookup: ReturnType<typeof lineQuery>) {
  const line = await sql(
    db,
    lookup.query,
    ...lookup.params,
  ).first<CommissionLine>();
  if (!line) missing("Sale product");
  if (line.business_type !== spaMassageBusinessType)
    throw new PosError(
      403,
      "FORBIDDEN",
      "Sale product commissions are available for Spa & Massage businesses.",
    );
  return line;
}

function responseOf(line: CommissionLine) {
  return respond({
    sale_id: line.sale_id,
    sale_product_id: line.sale_product_id,
    branch_id: line.branch_id,
    currency: line.currency,
    revision: line.revision,
    commissions: JSON.parse(line.commissions_json) as Commission[],
  });
}

const readyLine = `s.status NOT IN ('cancelled','reversed') AND s.reverses_sale_id IS NULL
  AND l.status NOT IN ('void','cancelled','reversed')`;
const eligibleEmployees = `NOT EXISTS (SELECT 1 FROM json_each(?) selected
  WHERE NOT EXISTS (
    SELECT 1 FROM employee e JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id
    WHERE e.business_id=? AND eb.branch_id=? AND e.id=selected.value->>'employee_id' AND ${posAssignableEmployeeSql}
  ) AND NOT EXISTS (
    SELECT 1 FROM sale_product_commission saved WHERE saved.sale_product_id=?
    AND saved.employee_id=selected.value->>'employee_id' AND saved.rate_type=selected.value->>'rate_type'
    AND ${commissionRateInMinor("saved.rate", "?")}=selected.value->>'rate'
    AND saved.duration_min IS selected.value->>'duration_min' AND saved.note IS selected.value->>'note'
  ))`;

async function commissionUpdate(
  context: PosContext,
  line: CommissionLine,
  body: Record<string, unknown>,
  admin = false,
) {
  const { db, identity, now } = context;
  if (integer(body.revision, "sale revision", 1) !== line.revision)
    conflict(
      "This sale changed. Refresh before saving commissions.",
      "BILL_CHANGED",
    );
  if (
    ["cancelled", "reversed"].includes(line.sale_status) ||
    line.reverses_sale_id ||
    ["void", "cancelled", "reversed"].includes(line.line_status)
  )
    conflict(
      "Commissions can only be changed on a current sale product.",
      "SALE_COMMISSION_UNAVAILABLE",
    );
  const rows = preserveCommissionDurations(
    readCommissions(body.commissions),
    readCommissions(JSON.parse(line.commissions_json)),
  );
  const encoded = JSON.stringify(rows);
  const eligibleArgs = [
    encoded,
    line.business_id,
    line.branch_id,
    line.sale_product_id,
    line.currency,
  ];
  if (
    !(await sql(
      db,
      `SELECT 1 WHERE ${eligibleEmployees}`,
      ...eligibleArgs,
    ).first())
  )
    invalid("Choose active employees enabled for POS assignment at the sale's branch.");

  const guard: Guard = {
    query: `EXISTS (
      SELECT 1 FROM sale_products l JOIN sales s ON s.id=l.sale_id
      JOIN businesses b ON b.id=s.business_id
      WHERE l.id=? AND s.id=? AND s.business_id=? AND s.branch_id=? AND s.revision=?
        AND b.business_type=? AND ${readyLine}${
          admin
            ? `
        AND EXISTS (SELECT 1 FROM memberships m WHERE m.business_id=s.business_id
          AND m.user_id=? AND ${attendanceGrant("s.branch_id")})`
            : ""
        }
    ) AND ${eligibleEmployees}`,
    params: [
      line.sale_product_id,
      line.sale_id,
      line.business_id,
      line.branch_id,
      line.revision,
      spaMassageBusinessType,
      ...(admin ? [identity.user_id] : []),
      ...eligibleArgs,
    ],
  };
  const writes = [
    sql(
      db,
      `DELETE FROM sale_product_commission WHERE business_id=? AND branch_id=? AND sale_product_id=?`,
      line.business_id,
      line.branch_id,
      line.sale_product_id,
    ),
    sql(
      db,
      `INSERT INTO sale_product_commission(business_id,branch_id,sale_product_id,employee_id,rate_type,rate,duration_min,note)
      SELECT ?,?,?,value->>'employee_id',value->>'rate_type',${commissionRateInMajor("value->>'rate'", "?")},
        value->>'duration_min',value->>'note' FROM json_each(?)`,
      line.business_id,
      line.branch_id,
      line.sale_product_id,
      line.currency,
      encoded,
    ),
    sql(
      db,
      `UPDATE sales SET revision=revision+1,updated_at=?,updated_by=? WHERE business_id=? AND id=?`,
      now,
      identity.user_id,
      line.business_id,
      line.sale_id,
    ),
  ];
  return { guard, writes };
}

function isMethodSupported(request: Request) {
  return request.method === "GET" || request.method === "PUT";
}

export async function manageAdminSaleProductCommissions(
  request: Request,
  env: Env,
  auth: SaleAdmin,
  deps: PosDependencies,
  saleId: string,
  productId: string,
) {
  if (!isMethodSupported(request))
    return respond({ error: "Method not allowed" }, 405);
  const lookup = lineQuery(auth, saleId, productId);
  const line = await readLine(env.DB, lookup);
  if (request.method === "GET") return responseOf(line);
  const { context } = await adminSaleContext(
    request,
    env,
    auth,
    deps,
    line.branch_id,
  );
  const body = await bodyOf(request);
  const command = await AdminSaleCommand.read(request, context, body);
  if (!(await command.replay())) {
    const { guard, writes } = await commissionUpdate(context, line, body, true);
    await command.commit(200, guard, writes, saleId);
  }
  return responseOf(await readLine(env.DB, lookup));
}

export async function manageRegisterSaleProductCommissions(
  request: Request,
  context: PosContext,
  saleId: string,
  productId: string,
) {
  if (!isMethodSupported(request))
    return respond({ error: "Method not allowed" }, 405);
  const lookup = lineQuery(
    {
      businessId: context.identity.business_id,
      branchId: context.profile.branch_id,
      profileId: context.profile.id,
    },
    saleId,
    productId,
  );
  const line = await readLine(context.db, lookup);
  if (request.method === "GET") return responseOf(line);
  const command = await Command.read(request, context);
  if (command instanceof Response) return command;
  try {
    const { guard, writes } = await commissionUpdate(
      context,
      line,
      command.body,
    );
    return await command.commit(200, guard, writes, {
      query: `SELECT json_object('sale_id',?,'sale_product_id',?,'branch_id',?,'currency',?,
        'revision',?,'commissions',json(${saleProductCommissionsJson("?")})) AS value`,
      params: [
        saleId,
        productId,
        line.branch_id,
        line.currency,
        line.revision + 1,
        productId,
      ],
    });
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    throw error;
  }
}
