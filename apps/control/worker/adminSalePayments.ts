import {
  currencyOf,
  integer,
  invalid,
  list,
  object,
  optionalText,
  recordId,
  sql,
  type PosContext,
  type PosCurrency,
} from "./posApiCore";
import { secondaryToPrimary } from "./posApiCatalog";

export function adminSaleDate(value: unknown, field = "date") {
  if (
    typeof value !== "string" ||
    !/^\d{4}-\d{2}-\d{2}$/.test(value) ||
    value.startsWith("0000-")
  )
    invalid("Choose a valid " + field);
  const date = new Date(value + "T00:00:00Z");
  if (
    !Number.isFinite(date.valueOf()) ||
    date.toISOString().slice(0, 10) !== value
  )
    invalid("Choose a valid " + field);
  return value;
}
export type AdminPayment = {
  id: string;
  payment_type_id: string;
  payment_type_name: string;
  payment_kind: string;
  payment_type_group: string;
  currency: PosCurrency;
  amount_minor: number;
  entry_type: string;
  reference: string | null;
  payment_date: string;
};
export function paidInSaleCurrency(
  payments: Pick<AdminPayment, "currency" | "amount_minor">[],
  currency: PosCurrency,
  exchangeRate: string,
) {
  const sum = { USD: 0, KHR: 0 };
  for (const payment of payments) sum[payment.currency] += payment.amount_minor;
  const secondary = currency === "USD" ? "KHR" : "USD";
  return (
    sum[currency] + secondaryToPrimary(sum[secondary], currency, exchangeRate)
  );
}
export function adminPaymentState(total: number, paid: number) {
  if (paid > total)
    invalid(
      "Payments exceed the invoice total. Adjust the new payments or invoice items.",
    );
  return {
    paid_minor: paid,
    balance_minor: total - paid,
    payment_status:
      total === paid ? "paid" : paid > 0 ? "partially_paid" : "unpaid",
  };
}
export async function adminSalePayments(
  context: PosContext,
  value: unknown,
  customerId: string,
) {
  const input = list(value ?? [], "payments", 60);
  if (!input.length) return [];
  const [types, customer] = await Promise.all([
    sql(
      context.db,
      "SELECT id,name,kind,currency,payment_type_group FROM pos_payment_types WHERE business_id=?",
      context.identity.business_id,
    ).all<{
      id: string;
      name: string;
      kind: string;
      currency: PosCurrency | null;
      payment_type_group: string;
    }>(),
    sql(
      context.db,
      "SELECT is_walk_in FROM pos_customers WHERE business_id=? AND id=?",
      context.identity.business_id,
      customerId,
    ).first<{ is_walk_in: number }>(),
  ]);
  const ids = new Set<string>();
  return input.map((raw) => {
    const entry = object(raw);
    const id = recordId(entry.id, "payment row ID");
    if (ids.has(id)) invalid("Duplicate payment row");
    ids.add(id);
    const type = types.results.find(
      (type) => type.id === recordId(entry.payment_type_id, "payment type"),
    );
    if (!type) invalid("Choose a payment type from this business");
    const currency = currencyOf(entry.currency);
    if (type.currency && type.currency !== currency)
      invalid("The payment currency does not match the payment type");
    if (
      ["On Account", "FOC"].includes(type.payment_type_group) &&
      (!customer || customer.is_walk_in)
    )
      invalid("This payment type requires a named customer");
    return {
      id,
      payment_type_id: type.id,
      payment_type_name: type.name,
      payment_kind: type.kind,
      payment_type_group: type.payment_type_group,
      currency,
      amount_minor: integer(entry.amount_minor, "payment amount", 1),
      entry_type: "tender",
      reference: optionalText(entry.reference, "payment reference", 160),
      payment_date: adminSaleDate(entry.payment_date, "payment date"),
    };
  });
}

// Aggregate the secondary currency before converting, as in the POS tender engine.
export function salePaidMinorSql(alias = "s") {
  const same = `COALESCE((SELECT SUM(p.amount_minor) FROM active_sale_payments p WHERE p.sale_id=${alias}.id AND p.currency=${alias}.currency),0)`;
  const other = `COALESCE((SELECT SUM(p.amount_minor) FROM active_sale_payments p WHERE p.sale_id=${alias}.id AND p.currency<>${alias}.currency),0)`;
  return `(${same}+CAST(round(${other}*CASE ${alias}.currency WHEN 'USD' THEN 100.0 ELSE 0.01 END/CAST(${alias}.secondary_exchange_rate AS REAL)) AS INTEGER))`;
}
export function salePaymentFieldsSql(alias = "s", paid = salePaidMinorSql(alias)) {
  const total = `(${alias}.total_minor+${alias}.tip_minor+${alias}.currency_rounding_minor)`;
  return `${paid} AS paid_minor,MAX(0,${total}-${paid}) AS balance_minor,
    CASE WHEN ${alias}.status='paid' OR ${paid}>=${total} THEN 'paid' WHEN ${paid}>0 THEN 'partially_paid' ELSE 'unpaid' END AS payment_status`;
}
