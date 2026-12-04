import { adminSaleDate } from "./adminSalePayments";
import {
  bodyOf,
  conflict,
  currencyOf,
  integer,
  invalid,
  list,
  missing,
  newId,
  object,
  optionalText,
  pageOf,
  recordId,
  respond,
  sql,
  string,
  type PosCurrency,
} from "./posApiCore";

type Balance = {
  customer_id: string;
  currency: PosCurrency;
  charged_minor: number;
  repaid_minor: number;
  balance_minor: number;
  updated_at: string;
};
type Repayment = {
  id: string;
  customer_id: string;
  request_hash: string;
  status: string;
};
const balanceColumns =
  "customer_id,currency,charged_minor,repaid_minor,balance_minor,updated_at";
const allocatedSql = `(SELECT COALESCE(SUM(a.amount_minor),0) FROM customer_repayment_allocations a
  JOIN customer_repayments r ON r.id=a.repayment_id AND r.business_id=a.business_id AND r.status='posted'
  WHERE a.sale_id=s.id AND a.currency=p.currency)`;

export async function attachCustomerCredit(
  db: D1Database,
  businessId: string,
  customers: Record<string, unknown>[],
) {
  if (!customers.length) return customers;
  const { results } = await sql(
    db,
    `SELECT ${balanceColumns} FROM customer_credit_balances
    WHERE business_id=? AND customer_id IN (SELECT value FROM json_each(?)) ORDER BY currency`,
    businessId,
    JSON.stringify(customers.map((row) => row.id)),
  ).all<Balance>();
  const byCustomer = new Map<string, Balance[]>();
  for (const row of results) {
    const saved = byCustomer.get(row.customer_id) ?? [];
    saved.push(row);
    byCustomer.set(row.customer_id, saved);
  }
  return customers.map((customer) => {
    const credit = byCustomer.get(String(customer.id)) ?? [];
    return {
      ...customer,
      credit_balances: credit,
      total_credit_minor: {
        USD: credit.find((row) => row.currency === "USD")?.balance_minor ?? 0,
        KHR: credit.find((row) => row.currency === "KHR")?.balance_minor ?? 0,
      },
    };
  });
}

async function customer(db: D1Database, businessId: string, id: string) {
  const row = await sql(
    db,
    `SELECT c.*,g.name AS customer_group_name,
    EXISTS(SELECT 1 FROM pos_customer_photos p WHERE p.customer_id=c.id) AS has_uploaded_photo
    FROM pos_customers c LEFT JOIN pos_customer_groups g ON g.business_id=c.business_id AND g.id=c.customer_group_id
    WHERE c.business_id=? AND c.id=?`,
    businessId,
    id,
  ).first<Record<string, unknown>>();
  if (!row) missing("Customer");
  return row;
}

const repaymentSelect = `SELECT r.id,r.currency,r.amount_minor,r.payment_type_id,r.payment_type_name,r.payment_type_group,
  r.payment_date,r.reference,r.note,r.status,r.created_at,r.created_by,r.voided_at,r.voided_by,r.void_reason,
  (SELECT display_name FROM users WHERE id=r.created_by) AS created_by_name,
  (SELECT display_name FROM users WHERE id=r.voided_by) AS voided_by_name,
  json((SELECT json_group_array(json_object('sale_id',a.sale_id,'amount_minor',a.amount_minor,'document_number',s.document_number))
    FROM customer_repayment_allocations a JOIN sales s ON s.id=a.sale_id AND s.business_id=a.business_id
    WHERE a.repayment_id=r.id AND a.business_id=r.business_id)) AS allocations
  FROM customer_repayments r WHERE r.business_id=? AND r.customer_id=?`;

function parseRepayment(row: Record<string, unknown>) {
  return {
    ...row,
    allocations:
      typeof row.allocations === "string"
        ? JSON.parse(row.allocations)
        : row.allocations,
  };
}
async function repaymentResult(
  db: D1Database,
  businessId: string,
  customerId: string,
  id: string,
  status = 200,
) {
  const row = await sql(
    db,
    repaymentSelect + " AND r.id=?",
    businessId,
    customerId,
    id,
  ).first<Record<string, unknown>>();
  if (!row) missing("Repayment");
  return respond(parseRepayment(row), status);
}

async function detail(
  db: D1Database,
  businessId: string,
  id: string,
  today: string,
  row: Record<string, unknown>,
) {
  const [balances, stats, recent, types] = await db.batch([
    sql(
      db,
      `SELECT ${balanceColumns} FROM customer_credit_balances WHERE business_id=? AND customer_id=? ORDER BY currency`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT currency,COALESCE(SUM(total_minor+tip_minor+currency_rounding_minor),0) AS total_spend_minor,
      SUM(CASE WHEN reverses_sale_id IS NULL AND NOT EXISTS(SELECT 1 FROM sales reversal WHERE reversal.reverses_sale_id=s.id) THEN 1 ELSE 0 END) AS visit_count,
      strftime('%Y-%m-%dT%H:%M:%fZ',MAX(CASE WHEN reverses_sale_id IS NULL AND NOT EXISTS(SELECT 1 FROM sales reversal WHERE reversal.reverses_sale_id=s.id)
        THEN julianday(COALESCE(settled_at,created_at)) END)) AS last_visit
      FROM sales s WHERE business_id=? AND customer_id=? AND status='paid' GROUP BY currency`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT id,document_number,status,currency,total_minor,tip_minor,currency_rounding_minor,created_at,settled_at,reverses_sale_id,
      EXISTS(SELECT 1 FROM sales reversal WHERE reversal.reverses_sale_id=s.id) AS is_reversed
      FROM sales s WHERE business_id=? AND customer_id=? ORDER BY created_at DESC,id LIMIT 10`,
      businessId,
      id,
    ),
    sql(
      db,
      `SELECT id,name,currency,payment_type_group FROM pos_payment_types WHERE business_id=?
      AND payment_type_group NOT IN ('On Account','FOC') ORDER BY name,id`,
      businessId,
    ),
  ]);
  return respond({
    customer: row,
    credit_balances: balances.results,
    business_date: today,
    statistics: stats.results,
    recent_sales: recent.results,
    repayment_payment_types: types.results,
  });
}

async function invoices(
  db: D1Database,
  url: URL,
  businessId: string,
  id: string,
) {
  const currency = url.searchParams.get("currency");
  if (currency) currencyOf(currency);
  const query = `SELECT s.id AS sale_id,s.document_number,s.business_date,s.created_at,s.currency AS sale_currency,p.currency,
    SUM(p.amount_minor) AS charged_minor,${allocatedSql} AS repaid_minor,
    SUM(p.amount_minor)-${allocatedSql} AS balance_minor
    FROM sales s JOIN sale_payments p ON p.sale_id=s.id
    WHERE s.business_id=? AND s.customer_id=? AND s.status<>'cancelled' AND s.reverses_sale_id IS NULL
      AND NOT EXISTS(SELECT 1 FROM sales reversal WHERE reversal.reverses_sale_id=s.id)
      AND p.payment_type_group='On Account' AND p.cancelled_at_revision IS NULL
      ${currency ? "AND p.currency=?" : ""}
    GROUP BY s.id,p.currency HAVING balance_minor>0 ORDER BY s.created_at,s.id,p.currency`;
  return respond(
    await pageOf(
      db,
      url,
      "invoices",
      query,
      currency ? [businessId, id, currency] : [businessId, id],
    ),
  );
}

async function createRepayment(
  request: Request,
  db: D1Database,
  businessId: string,
  customerId: string,
  actor: string,
  today: string,
) {
  const body = await bodyOf(request);
  const currency = currencyOf(body.currency);
  const paymentTypeId = recordId(body.payment_type_id, "payment type");
  const paymentDate = adminSaleDate(body.payment_date, "payment date");
  if (paymentDate > today)
    invalid("The repayment date cannot be in the future");
  const reference = optionalText(body.reference, "reference", 160);
  const note = optionalText(body.note, "note", 1000);
  const entries = list(body.allocations, "invoice allocations", 100)
    .map((raw) => {
      const entry = object(raw);
      return {
        sale_id: recordId(entry.sale_id, "invoice"),
        amount_minor: integer(entry.amount_minor, "allocated amount", 1),
      };
    })
    .sort((a, b) => a.sale_id.localeCompare(b.sale_id));
  if (
    !entries.length ||
    new Set(entries.map((entry) => entry.sale_id)).size !== entries.length
  )
    invalid("Choose one or more distinct invoices");
  const amount = entries.reduce((sum, entry) => sum + entry.amount_minor, 0);
  integer(amount, "repayment amount", 1);
  if (
    body.amount_minor !== undefined &&
    integer(body.amount_minor, "repayment amount", 1) !== amount
  )
    invalid("Invoice allocations must equal the repayment amount");
  const key = string(
    request.headers.get("idempotency-key"),
    "idempotency key",
    128,
  );
  const normalized = JSON.stringify({
    customerId,
    currency,
    paymentTypeId,
    paymentDate,
    reference,
    note,
    entries,
  });
  const hash = Array.from(
    new Uint8Array(
      await crypto.subtle.digest(
        "SHA-256",
        new TextEncoder().encode(normalized),
      ),
    ),
    (value) => value.toString(16).padStart(2, "0"),
  ).join("");
  const replay = async () => {
    const saved = await sql(
      db,
      "SELECT id,customer_id,request_hash,status FROM customer_repayments WHERE business_id=? AND idempotency_key=?",
      businessId,
      key,
    ).first<Repayment>();
    if (!saved) return null;
    if (saved.customer_id !== customerId || saved.request_hash !== hash)
      conflict(
        "This repayment key was already used for a different request",
        "IDEMPOTENCY_CONFLICT",
      );
    return repaymentResult(db, businessId, customerId, saved.id, 200);
  };
  const previous = await replay();
  if (previous) return previous;
  const type = await sql(
    db,
    `SELECT id,name,currency,payment_type_group FROM pos_payment_types
    WHERE business_id=? AND id=? AND payment_type_group NOT IN ('On Account','FOC')`,
    businessId,
    paymentTypeId,
  ).first<{
    name: string;
    currency: string | null;
    payment_type_group: string;
  }>();
  if (!type || (type.currency && type.currency !== currency))
    invalid("Choose a collection payment type matching the repayment currency");
  const id = newId("repayment"),
    now = new Date().toISOString();
  try {
    await db.batch([
      sql(
        db,
        `INSERT INTO customer_repayments(id,business_id,customer_id,currency,amount_minor,payment_type_id,payment_type_name,
        payment_type_group,payment_date,reference,note,created_at,created_by,idempotency_key,request_hash)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
        id,
        businessId,
        customerId,
        currency,
        amount,
        paymentTypeId,
        type.name,
        type.payment_type_group,
        paymentDate,
        reference,
        note,
        now,
        actor,
        key,
        hash,
      ),
      ...entries.map((entry) =>
        sql(
          db,
          `INSERT INTO customer_repayment_allocations(business_id,customer_id,currency,repayment_id,sale_id,amount_minor)
        VALUES(?,?,?,?,?,?)`,
          businessId,
          customerId,
          currency,
          id,
          entry.sale_id,
          entry.amount_minor,
        ),
      ),
    ]);
  } catch (error) {
    const repeated = await replay();
    if (repeated) return repeated;
    throw error;
  }
  return repaymentResult(db, businessId, customerId, id, 201);
}

export async function handleCustomerCredit(
  request: Request,
  url: URL,
  db: D1Database,
  auth: { businessId: string; userId: string },
  customerId: string,
  action: string,
  today: string,
  repaymentId?: string,
) {
  const row = await customer(db, auth.businessId, customerId);
  if (action === "detail" && request.method === "GET")
    return detail(db, auth.businessId, customerId, today, row);
  if (action === "credit-invoices" && request.method === "GET")
    return invoices(db, url, auth.businessId, customerId);
  if (action === "repayments" && !repaymentId) {
    if (request.method === "GET") {
      const data = await pageOf(
        db,
        url,
        "repayments",
        repaymentSelect + " ORDER BY r.created_at DESC,r.id",
        [auth.businessId, customerId],
      );
      return respond({
        ...data,
        repayments: (data.repayments as Record<string, unknown>[]).map(
          parseRepayment,
        ),
      });
    }
    if (request.method === "POST")
      return createRepayment(
        request,
        db,
        auth.businessId,
        customerId,
        auth.userId,
        today,
      );
  }
  if (action === "void" && repaymentId && request.method === "POST") {
    const body = await bodyOf(request);
    const reason = string(body.reason, "void reason", 500);
    const result = await sql(
      db,
      `UPDATE customer_repayments SET status='void',voided_at=?,voided_by=?,void_reason=?
      WHERE business_id=? AND customer_id=? AND id=? AND status='posted'`,
      new Date().toISOString(),
      auth.userId,
      reason,
      auth.businessId,
      customerId,
      repaymentId,
    ).run();
    if (
      !result.meta.changes &&
      !(await sql(
        db,
        "SELECT 1 FROM customer_repayments WHERE business_id=? AND customer_id=? AND id=?",
        auth.businessId,
        customerId,
        repaymentId,
      ).first())
    )
      missing("Repayment");
    return repaymentResult(db, auth.businessId, customerId, repaymentId);
  }
  return respond(
    { error: "Method not allowed", code: "METHOD_NOT_ALLOWED" },
    405,
  );
}
