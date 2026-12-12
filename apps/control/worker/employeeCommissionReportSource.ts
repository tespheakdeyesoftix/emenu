import {
  employeeCommissionDetailPageSize,
  type EmployeeCommissionDetailColumn,
  type EmployeeCommissionDetailSort,
  type EmployeeCommissionFilters,
  type EmployeeCommissionRate,
} from "../../../shared/employeeCommissionSummary";
import type {
  PayrollBranch,
  PayrollCurrency,
} from "../../../shared/employeePayroll";
import type { AttendanceActor } from "./attendanceAccess";
import { payrollBranchAccess } from "./payrollWorkflow";
import { respond, sql } from "./posApiCore";
import type { SummaryLine, SummarySale } from "./saleSummaryMath";

export type CommissionBill = Pick<
  SummarySale,
  | "id"
  | "business_date"
  | "currency"
  | "secondary_exchange_rate"
  | "subtotal_minor"
  | "discount_minor"
  | "tax_minor"
  | "total_minor"
  | "tax_mode"
  | "tax_rate_bps"
  | "tax_rule_json"
> & {
  created_at: string;
  refunded: number;
};
export type CommissionBillLine = Pick<
  SummaryLine,
  | "id"
  | "sale_id"
  | "line_number"
  | "quantity"
  | "unit_price_minor"
  | "subtotal_minor"
  | "discount_minor"
  | "tax_minor"
  | "allow_discount"
  | "discount_bps"
> & {
  service_duration_min: number | null;
};
type LiveCommission = {
  sale_id: string;
  line_id: string;
  employee_id: string;
  rate_type: EmployeeCommissionRate;
  rate_minor: number;
  duration_min: number | null;
};
type IncludedCommission = Omit<
  LiveCommission,
  "rate_minor" | "duration_min"
> & {
  amount_minor: number;
  currency: PayrollCurrency;
  original_currency: PayrollCurrency;
  exchange_rate: string | null;
};
export type CommissionBillData = {
  bill: CommissionBill;
  lines: CommissionBillLine[];
  live: LiveCommission[];
  included: IncludedCommission[];
};

type EmployeeCommissionScope = {
  employeeId: string;
  rate: EmployeeCommissionRate | "all";
};

function hasCommission(employee?: EmployeeCommissionScope) {
  const forEmployee = employee
    ? "AND c.employee_id=?7 AND (?8='all' OR c.rate_type=?8)"
    : "";
  return `(EXISTS (
  SELECT 1 FROM sale_products l
  CROSS JOIN sale_product_commission c ON c.sale_product_id=l.id AND c.business_id=s.business_id AND c.branch_id=s.branch_id
  WHERE l.sale_id=s.id AND l.status NOT IN ('void','cancelled') ${forEmployee}
) OR EXISTS (
  SELECT 1 FROM payroll_commission_claim c WHERE c.business_id=s.business_id AND c.sale_id=s.id
    AND c.earning_branch_id=s.branch_id AND c.issued_at IS NOT NULL ${forEmployee}
))`;
}

export async function readEmployeeCommissionOptions(
  db: D1Database,
  actor: AttendanceActor,
) {
  const { results } = await sql(
    db,
    `
    SELECT b.id,b.name,b.is_active AS isActive FROM branches b
    WHERE b.business_id=?1 AND ${payrollBranchAccess("b.business_id", "b.id", "?2")}
      AND (b.is_active=1 OR EXISTS (
        SELECT 1 FROM sales s WHERE s.business_id=b.business_id AND s.branch_id=b.id
          AND s.status='paid' AND s.reverses_sale_id IS NULL AND ${hasCommission()}
      ))
    ORDER BY b.name COLLATE NOCASE,b.id`,
    actor.businessId,
    actor.userId,
  ).all<PayrollBranch>();
  return respond({ branches: results });
}

const batchSize = 200;

function permittedBranches(filters: EmployeeCommissionFilters) {
  return `SELECT b.id FROM branches b WHERE b.business_id=?1
    ${filters.branchId ? "AND b.id=?2" : ""}
    AND ${payrollBranchAccess("b.business_id", "b.id", "?3")}`;
}

function paidCommissionSaleScope(filters: EmployeeCommissionFilters) {
  return `s.business_id=?1 AND s.status='paid' AND s.reverses_sale_id IS NULL
    ${filters.branchId ? "AND s.branch_id=?2" : ""}
    AND s.branch_id IN allowed`;
}

function saleScope(filters: EmployeeCommissionFilters) {
  return `${paidCommissionSaleScope(filters)} AND s.business_date BETWEEN ?4 AND ?5`;
}

const isRefunded = `EXISTS (
  SELECT 1 FROM sales r WHERE r.reverses_sale_id=s.id AND r.business_id=s.business_id AND r.status='paid'
)`;

export async function employeeCommissionKpiAmounts(
  db: D1Database,
  actor: AttendanceActor,
  employeeId: string,
  from: string,
  to: string,
) {
  const filters = { branchId: "", from, to };
  const paymentDue = "p.net_minor>0 AND payment.payslip_id IS NULL";
  return sql(
    db,
    `WITH allowed AS MATERIALIZED (${permittedBranches(filters)}), amounts AS (
      SELECT s.business_date AS date,c.rate_type AS rate,c.amount_minor AS amount,p.currency AS currency,
        c.original_currency AS originalCurrency,c.exchange_rate AS exchangeRate,(${paymentDue}) AS isUnpaid
      FROM payroll_payslip p
      CROSS JOIN payroll_payslip_line l ON l.business_id=p.business_id AND l.payslip_id=p.id
      CROSS JOIN payroll_commission_claim c ON c.business_id=l.business_id AND c.payslip_line_id=l.id
      LEFT JOIN sales s ON s.business_id=c.business_id AND s.id=c.sale_id AND s.branch_id=c.earning_branch_id
        AND s.status='paid' AND s.reverses_sale_id IS NULL
      LEFT JOIN payroll_payment payment ON payment.business_id=p.business_id AND payment.payslip_id=p.id
      WHERE p.business_id=?1 AND p.employee_id=?6 AND c.employee_id=?6 AND c.issued_at IS NOT NULL
        AND c.earning_branch_id IN allowed AND (s.business_date IS NULL OR s.business_date<=?5)
        AND (s.business_date>=?4 OR (${paymentDue}))
      UNION ALL
      SELECT s.business_date,c.rate_type,c.rate_minor,s.currency,s.currency,s.secondary_exchange_rate,1
      FROM sale_product_commission c
      JOIN sale_products l ON l.id=c.sale_product_id
      JOIN sales s ON s.business_id=c.business_id AND s.id=l.sale_id AND s.branch_id=c.branch_id
      WHERE ${paidCommissionSaleScope(filters)} AND s.business_date<=?5
        AND c.employee_id=?6 AND l.status NOT IN ('void','cancelled')
        AND NOT ${isRefunded}
        AND NOT EXISTS (
          SELECT 1 FROM payroll_commission_claim i WHERE i.business_id=c.business_id AND i.sale_product_id=l.id
            AND i.employee_id=c.employee_id AND i.rate_type=c.rate_type
            AND i.sale_id=s.id AND i.earning_branch_id=s.branch_id AND i.issued_at IS NOT NULL
        )
    ) SELECT coalesce(date=?5,0) AS isToday,coalesce(date>=?4,0) AS isMonthToDate,isUnpaid,
      rate,amount,currency,originalCurrency,exchangeRate,count(*) AS quantity
      FROM amounts GROUP BY isToday,isMonthToDate,isUnpaid,rate,amount,currency,originalCurrency,exchangeRate`,
    actor.businessId,
    filters.branchId,
    actor.userId,
    filters.from,
    filters.to,
    employeeId,
  ).all<{
    isToday: number;
    isMonthToDate: number;
    isUnpaid: number;
    rate: EmployeeCommissionRate;
    amount: number;
    currency: PayrollCurrency;
    originalCurrency: PayrollCurrency;
    exchangeRate: string | null;
    quantity: number;
  }>();
}

type CommissionBillSelection =
  | { date: string; id: string; employee?: EmployeeCommissionScope }
  | { saleIds: string[] };

export async function loadCommissionBillBatch(
  db: D1Database,
  actor: AttendanceActor,
  filters: EmployeeCommissionFilters,
  selection: CommissionBillSelection,
) {
  const byIds = "saleIds" in selection;
  const employee = byIds ? undefined : selection.employee;
  const { results } = await sql(
    db,
    `WITH allowed AS MATERIALIZED (
      ${permittedBranches(filters)}
    ), bills AS MATERIALIZED (
      SELECT s.id,s.branch_id,s.business_date,s.created_at,s.currency,s.secondary_exchange_rate,
        s.subtotal_minor,s.discount_minor,s.tax_minor,s.total_minor,s.tax_mode,s.tax_rate_bps,s.tax_rule_json,
        ${isRefunded} AS refunded
      FROM ${byIds ? "json_each(?6) ids CROSS JOIN sales s ON s.id=ids.value" : "sales s"}
      WHERE ${saleScope(filters)}
        ${byIds ? "" : `AND (s.business_date,s.id)>(?4,?6) AND ${hasCommission(employee)}`}
      ORDER BY s.business_date,s.id LIMIT ${batchSize}
    ), lines AS MATERIALIZED (
      SELECT l.id,l.sale_id,l.line_number,l.quantity,l.unit_price_minor,l.subtotal_minor,l.discount_minor,
        l.tax_minor,l.allow_discount,l.discount_bps,l.service_duration_min,b.branch_id
      FROM bills b CROSS JOIN sale_products l ON l.sale_id=b.id
      WHERE l.status NOT IN ('void','cancelled') AND b.refunded=0
    )
    SELECT 'bill' AS kind, json_object(
      'id',id,'business_date',business_date,'created_at',created_at,'currency',currency,'secondary_exchange_rate',secondary_exchange_rate,
      'subtotal_minor',subtotal_minor,'discount_minor',discount_minor,'tax_minor',tax_minor,'total_minor',total_minor,
      'tax_mode',tax_mode,'tax_rate_bps',tax_rate_bps,'tax_rule_json',tax_rule_json,'refunded',refunded
    ) AS payload FROM bills
    UNION ALL
    SELECT 'line',json_object('id',l.id,'sale_id',sale_id,'line_number',line_number,'quantity',quantity,
      'unit_price_minor',unit_price_minor,'subtotal_minor',subtotal_minor,'discount_minor',discount_minor,
      'tax_minor',tax_minor,'allow_discount',allow_discount,'discount_bps',discount_bps,'service_duration_min',service_duration_min)
    FROM lines l
    UNION ALL
    SELECT 'live',json_object('sale_id',l.sale_id,'line_id',l.id,'employee_id',c.employee_id,'rate_type',c.rate_type,
      'rate_minor',c.rate_minor,'duration_min',c.duration_min)
    FROM lines l CROSS JOIN sale_product_commission c ON c.sale_product_id=l.id AND c.business_id=?1 AND c.branch_id=l.branch_id
    UNION ALL
    SELECT 'included',json_object('sale_id',c.sale_id,'line_id',c.sale_product_id,'employee_id',c.employee_id,'rate_type',c.rate_type,
      'amount_minor',c.amount_minor,'currency',p.currency,'original_currency',c.original_currency,'exchange_rate',c.exchange_rate)
    FROM bills b CROSS JOIN payroll_commission_claim c ON c.business_id=?1 AND c.sale_id=b.id AND c.earning_branch_id=b.branch_id AND c.issued_at IS NOT NULL
    JOIN payroll_payslip_line l ON l.business_id=c.business_id AND l.id=c.payslip_line_id
    JOIN payroll_payslip p ON p.business_id=l.business_id AND p.id=l.payslip_id
    `,
    actor.businessId,
    filters.branchId,
    actor.userId,
    byIds ? filters.from : selection.date,
    filters.to,
    byIds ? JSON.stringify(selection.saleIds) : selection.id,
    ...(employee ? [employee.employeeId, employee.rate] : []),
  ).all<{ kind: "bill" | "line" | "live" | "included"; payload: string }>();
  const bills = new Map<string, CommissionBillData>();
  for (const { kind, payload } of results) {
    if (kind !== "bill") continue;
    const bill = JSON.parse(payload) as CommissionBill;
    bills.set(bill.id, { bill, lines: [], live: [], included: [] });
  }
  for (const { kind, payload } of results) {
    if (kind === "bill") continue;
    const data = JSON.parse(payload);
    const bill = bills.get(data.sale_id)!;
    if (kind === "line") bill.lines.push(data as CommissionBillLine);
    if (kind === "live") bill.live.push(data as LiveCommission);
    if (kind === "included") bill.included.push(data as IncludedCommission);
  }
  return bills;
}

export async function* scanCommissionBills(
  db: D1Database,
  actor: AttendanceActor,
  filters: EmployeeCommissionFilters,
  employee?: EmployeeCommissionScope,
) {
  let date = filters.from;
  let id = "";
  for (;;) {
    const bills = await loadCommissionBillBatch(db, actor, filters, {
      date,
      id,
      employee,
    });
    const ordered = [...bills.values()].sort(
      (a, b) =>
        compare(a.bill.business_date, b.bill.business_date) ||
        compare(a.bill.id, b.bill.id),
    );
    for (const bill of ordered) yield bill;
    if (ordered.length < batchSize) break;
    const last = ordered.at(-1)!.bill;
    date = last.business_date;
    id = last.id;
  }
}

type DetailIdentity = {
  saleId: string;
  lineId: string;
  rate: EmployeeCommissionRate;
};
type DetailDescription = {
  service: string | null;
  portion: string | null;
  minutes: number | null;
};
type DetailKey = DetailIdentity &
  DetailDescription & {
    date: string;
    createdAt: string;
  };

const detailDescription = `l.product_name AS service,l.portion_name AS portion,
  coalesce(c.duration_min,l.service_duration_min) AS minutes`;

function detailLineJoin(row: string) {
  return `LEFT JOIN sale_products l ON l.id=${row}.lineId AND l.sale_id=${row}.saleId`;
}

function detailCommissionJoin(row: string, employeeParameter: string) {
  return `LEFT JOIN sale_product_commission c ON c.sale_product_id=l.id AND c.business_id=?1
    AND c.employee_id=${employeeParameter} AND c.rate_type=${row}.rate`;
}

export async function employeeCommissionDescriptions(
  db: D1Database,
  businessId: string,
  employeeId: string,
  identities: DetailIdentity[],
) {
  const { results } = await sql(
    db,
    `WITH page AS (
      SELECT value->>'saleId' AS saleId,value->>'lineId' AS lineId,value->>'rate' AS rate FROM json_each(?3)
    )
    SELECT p.lineId,p.rate,${detailDescription} FROM page p
    ${detailLineJoin("p")}
    ${detailCommissionJoin("p", "?2")}`,
    businessId,
    employeeId,
    JSON.stringify(
      identities.map(({ saleId, lineId, rate }) => ({ saleId, lineId, rate })),
    ),
  ).all<DetailDescription & Pick<DetailIdentity, "lineId" | "rate">>();
  return new Map(
    results.map(({ lineId, rate, ...description }) => [
      `${lineId}:${rate}`,
      description,
    ]),
  );
}

export type CommissionDetailKeySort = {
  by: Exclude<
    EmployeeCommissionDetailColumn,
    "serviceMinor" | "commissionMinor"
  >;
  direction: EmployeeCommissionDetailSort["direction"];
};

export async function employeeCommissionPageKeys(
  db: D1Database,
  actor: AttendanceActor,
  filters: EmployeeCommissionFilters,
  employeeId: string,
  rate: EmployeeCommissionRate | "all",
  page: number,
  sort: CommissionDetailKeySort,
) {
  const sortValue = {
    createdAt: "m.createdTime",
    service: "lower(l.product_name)",
    rate: "m.rate='ot_rate'",
    portion: "lower(l.portion_name)",
    minutes: "coalesce(c.duration_min,l.service_duration_min)",
    included: `EXISTS (SELECT 1 FROM payroll_commission_claim a
      WHERE a.business_id=?1 AND a.sale_product_id=m.lineId AND a.employee_id=?6
        AND a.rate_type=m.rate AND a.sale_id=m.saleId AND a.issued_at IS NOT NULL)`,
  }[sort.by];
  const sortLines = ["service", "portion", "minutes"].includes(sort.by);
  const order = `sortValue ${sort.direction === "desc" ? "DESC" : "ASC"} NULLS LAST,createdTime,saleId,lineId,rate DESC`;
  const { results } = await sql(
    db,
    `WITH allowed AS MATERIALIZED (
      ${permittedBranches(filters)}
    ), sales_in_scope AS MATERIALIZED (
      SELECT s.id,s.business_id,s.branch_id,s.business_date,s.created_at
      FROM sales s WHERE ${saleScope(filters)}
    ), matching AS MATERIALIZED (
      SELECT s.id AS saleId,c.sale_product_id AS lineId,s.business_date AS date,s.created_at AS createdAt,c.rate_type AS rate
      FROM sales_in_scope s
      JOIN sale_products l ON l.sale_id=s.id
      JOIN sale_product_commission c ON c.sale_product_id=l.id AND c.business_id=?1
        AND c.branch_id=s.branch_id AND c.employee_id=?6
      WHERE l.status NOT IN ('void','cancelled') AND (?7='all' OR c.rate_type=?7) AND NOT ${isRefunded}
      UNION
      SELECT s.id,c.sale_product_id,s.business_date,s.created_at,c.rate_type
      FROM sales_in_scope s CROSS JOIN payroll_commission_claim c
        ON c.business_id=?1 AND c.sale_id=s.id AND c.earning_branch_id=s.branch_id
        AND c.employee_id=?6 AND c.issued_at IS NOT NULL
      WHERE (?7='all' OR c.rate_type=?7)
    ), counted AS (
      SELECT count(*) AS total FROM matching
    ), bounds AS (
      SELECT total,max(1,CAST((total+?8-1)/?8 AS INTEGER)) AS pages FROM counted
    ), paged AS MATERIALIZED (
      SELECT m.*,${sortValue} AS sortValue FROM (
        SELECT *,julianday(createdAt) AS createdTime FROM matching
      ) m
      ${sortLines ? detailLineJoin("m") : ""}
      ${sort.by === "minutes" ? detailCommissionJoin("m", "?6") : ""}
      ORDER BY ${order}
      LIMIT ?8 OFFSET (?8*(min(?9,(SELECT pages FROM bounds))-1))
    )
    SELECT b.total,b.pages,min(?9,b.pages) AS page,p.saleId,p.lineId,p.date,p.createdAt,p.rate,${detailDescription}
    FROM bounds b LEFT JOIN paged p ON 1
    ${detailLineJoin("p")}
    ${detailCommissionJoin("p", "?6")}
    ORDER BY ${order}`,
    actor.businessId,
    filters.branchId,
    actor.userId,
    filters.from,
    filters.to,
    employeeId,
    rate,
    employeeCommissionDetailPageSize,
    page,
  ).all<DetailKey & { total: number; pages: number; page: number }>();
  const metadata = results[0]!;
  return {
    total: metadata.total,
    pages: metadata.pages,
    page: metadata.page,
    keys: results.flatMap(
      ({ total: _total, page: _page, pages: _pages, ...key }) =>
        key.saleId === null ? [] : [key],
    ),
  };
}

function compare(a: string, b: string) {
  return a < b ? -1 : a > b ? 1 : 0;
}
