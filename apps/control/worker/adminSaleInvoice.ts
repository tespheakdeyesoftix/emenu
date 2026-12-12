import type { Env } from "./index";
import { posExchangeRateString } from "./currencyExchanges";
import { billDiscountBase, discountedSaleAmounts } from "./posApiSales";
import { adminSaleDiscount } from "./adminSaleDiscount";
import { saleLines } from "./posApiCatalog";
import { chooseSaleType, guardSaleTypes } from "./posSaleTypes";
import { chooseDeliveryCompany } from "./posDeliveryCompanies";
import {
  adminSaleDate,
  adminSalePayments,
  adminPaymentState,
  paidInSaleCurrency,
  type AdminPayment,
} from "./adminSalePayments";
import { adminSaleRecord, type AdminSaleRow } from "./adminSaleContext";
import { AdminSaleCommand } from "./adminSaleCommand";
import {
  conflict,
  boolean,
  integer,
  invalid,
  list,
  MAX_AMOUNT,
  missing,
  newId,
  object,
  optionalText,
  recordId,
  sql,
  type Guard,
  type PosContext,
  type PosDependencies,
  type PosProfile,
} from "./posApiCore";
import type { PosTaxRule } from "../../../shared/posProfile";
import { prepareAdminSaleNumber } from "./adminSaleNumbering";
import { prepareSaleActivity } from "./adminSaleActivity";
import { planSaleCommissions } from "./saleCommissionStorage";

export async function quoteAdminSale(
  env: Env,
  deps: PosDependencies,
  context: PosContext,
  taxes: {
    tax_rules: PosTaxRule[];
    default_tax_rule: PosTaxRule | null;
    tax_mode: string;
    tax_rate_bps: number;
  },
  body: Record<string, unknown>,
  existing: AdminSaleRow | null,
) {
  if (existing && existing.currency !== context.identity.currency)
    conflict(
      "The business currency changed. Review this invoice in its original currency.",
      "CURRENCY_CHANGED",
    );
  const saved = existing
    ? await adminSaleRecord(
        context.db,
        context.identity.business_id,
        existing.id,
      )
    : null;
  const applyTax =
    body.apply_tax === undefined
      ? undefined
      : boolean(body.apply_tax, "apply tax");
  const taxDisabled =
    applyTax === false ||
    (applyTax === undefined &&
      body.tax_rule_id === undefined &&
      saved?.receipt.apply_tax === false);
  const taxId =
    body.tax_rule_id === undefined
      ? saved?.receipt.tax_rule_id
      : body.tax_rule_id;
  const rule = taxDisabled
    ? null
    : ((taxId
        ? taxes.tax_rules.find((rule) => rule.id === taxId)
        : taxes.default_tax_rule) ?? null);
  if (!taxDisabled && taxId && !rule)
    invalid("The selected tax rule is no longer available");
  const mode = taxDisabled ? "disabled" : (rule?.tax_mode ?? taxes.tax_mode);
  const rate = taxDisabled
    ? 0
    : rule
      ? Math.round(rule.tax_1_rate * 100)
      : taxes.tax_rate_bps;
  const lines = await saleLines(
    env,
    deps,
    context,
    body.lines,
    existing?.currency ?? context.identity.currency,
    mode,
    rate,
    rule,
    saved?.lines ?? [],
  );
  const inputs = list(body.lines, "lines", 60).map(object);
  const keys = new Set<string>();
  const items = lines.map((line, index) => {
    const key = recordId(inputs[index].line_key, "line key");
    if (keys.has(key)) invalid("Duplicate invoice item");
    keys.add(key);
    return {
      ...line,
      portion_name:
        line.portion_id && !line.portion_name?.trim()
          ? "Normal"
          : line.portion_name,
      line_key: key,
      unit: optionalText(inputs[index].unit, "unit", 40),
    };
  });
  const billDiscount = adminSaleDiscount(
    body.bill_discount,
    JSON.parse(existing?.bill_discount_json ?? "null"),
  );
  const totals = discountedSaleAmounts(items, billDiscount, mode, rate, rule);
  totals.total_minor = Math.max(
    0,
    totals.total_minor + (existing?.split_rounding_minor ?? 0),
  );
  if (totals.total_minor > MAX_AMOUNT)
    invalid("The invoice exceeds the maximum supported amount");
  const payable =
    totals.total_minor +
    (existing?.tip_minor ?? 0) +
    (existing?.currency_rounding_minor ?? 0);
  const payments = await adminSalePayments(
    context,
    body.payments,
    String(
      body.customer_id ??
        existing?.customer_id ??
        context.config.default_customer_id,
    ),
  );
  const paid = paidInSaleCurrency(
    [...(saved?.payments ?? []), ...payments] as AdminPayment[],
    context.identity.currency,
    existing?.secondary_exchange_rate ??
      posExchangeRateString(context.identity.secondary_exchange_rate),
  );
  return {
    lines: items,
    bill_discount: billDiscount,
    bill_discount_base_minor: items.reduce(
      (sum, line) => sum + billDiscountBase(line),
      0,
    ),
    totals: { ...totals, payable_minor: payable },
    ...adminPaymentState(payable, paid),
    payments,
    saved,
    rule,
    mode,
    tax_rate_bps: rate,
  };
}

function insert(
  db: D1Database,
  table: string,
  values: Record<string, unknown>,
) {
  const keys = Object.keys(values);
  return sql(
    db,
    `INSERT INTO ${table}(${keys.join(",")}) VALUES(${keys.map(() => "?").join(",")})`,
    ...Object.values(values),
  );
}
export async function saveAdminSale(
  request: Request,
  env: Env,
  context: PosContext,
  selectedProfile: PosProfile | null,
  body: Record<string, unknown>,
  existing: AdminSaleRow | null,
  quote: Awaited<ReturnType<typeof quoteAdminSale>>,
  command: AdminSaleCommand,
) {
  const { db, identity, profile, now } = context;
  const businessId = identity.business_id;
  const branchId = profile.branch_id;
  const id = existing?.id ?? newId("sale");
  if (existing) {
    if (existing.branch_id !== branchId)
      invalid("An existing invoice must stay in its branch");
    if (
      existing.reverses_sale_id ||
      existing.status === "cancelled" ||
      existing.status === "bill_requested" ||
      (existing.origin !== "admin" && existing.status === "paid")
    )
      conflict(
        "This invoice cannot be edited in Admin Control",
        "SALE_NOT_EDITABLE",
      );
    if (integer(body.revision, "revision", 1) !== existing.revision)
      conflict("The invoice changed. Reload it before saving.", "BILL_CHANGED");
  }
  if (
    body.expected_total_minor !== undefined &&
    integer(body.expected_total_minor, "expected_total_minor", 0) !==
      quote.totals.total_minor
  )
    conflict(
      "The invoice total changed. Review the updated total.",
      "PRICE_CHANGED",
    );
  const date = adminSaleDate(
    body.posting_date ?? existing?.business_date ?? context.localDate,
    "invoice date",
  );
  const customerId = recordId(
    body.customer_id ??
      existing?.customer_id ??
      context.config.default_customer_id,
    "customer ID",
  );
  const customer = await sql(
    db,
    "SELECT id,name FROM pos_customers WHERE business_id=? AND id=?",
    businessId,
    customerId,
  ).first<{ id: string; name: string }>();
  if (!customer) missing("Customer");
  const tableId = body.table_id ? recordId(body.table_id, "table ID") : null;
  const table = tableId
    ? await sql(
        db,
        "SELECT id,code,label FROM restaurant_tables WHERE business_id=? AND branch_id=? AND id=? AND is_active=1",
        businessId,
        branchId,
        tableId,
      ).first<{ id: string; code: string; label: string }>()
    : null;
  if (tableId && !table) missing("Table in this branch");
  const dayId = body.working_day_id
    ? recordId(body.working_day_id, "working day ID")
    : null;
  const shiftId = body.shift_id
    ? recordId(body.shift_id, "cashier shift ID")
    : null;
  const [day, shift] = await Promise.all([
    dayId
      ? sql(
          db,
          "SELECT id,business_date FROM working_days WHERE business_id=? AND branch_id=? AND id=? AND (closed_at IS NULL OR id=?)",
          businessId,
          branchId,
          dayId,
          existing?.working_day_id ?? null,
        ).first<{ id: string; business_date: string }>()
      : null,
    shiftId
      ? sql(
          db,
          "SELECT id,profile_id,working_day_id FROM cashier_shifts WHERE business_id=? AND branch_id=? AND id=? AND (closed_at IS NULL OR id=?)",
          businessId,
          branchId,
          shiftId,
          existing?.shift_id ?? null,
        ).first<{
          id: string;
          profile_id: string;
          working_day_id: string | null;
        }>()
      : null,
  ]);
  if (dayId && !day) missing("Open working day in this branch");
  if (shiftId && !shift) missing("Open cashier shift in this branch");
  if (day && day.business_date !== date)
    invalid("The invoice date must match the selected working day");
  if (shift && selectedProfile && shift.profile_id !== selectedProfile.id)
    invalid("The cashier shift belongs to a different POS profile");
  if (shift && day && shift.working_day_id !== day.id)
    invalid("The cashier shift belongs to a different working day");
  const dayForSale = dayId ?? shift?.working_day_id ?? null;
  const saleType = await chooseSaleType(
    db,
    businessId,
    body.sale_type,
    context.config.default_sale_type,
    existing?.sale_type,
    false,
    null,
  );
  const company = await chooseDeliveryCompany(
    db,
    businessId,
    saleType.code,
    body.delivery_company,
    context.config.default_delivery_company,
    existing?.delivery_company,
  );
  const isPaid = quote.payment_status === "paid";
  const status = isPaid
    ? "paid"
    : existing?.status === "submitted"
      ? "submitted"
      : "open";
  const origin =
    !existing || existing.origin === "admin" || quote.payments.length
      ? "admin"
      : "pos";
  const values: Record<string, unknown> = {
    activity_json: await prepareSaleActivity(
      env,
      context,
      body.activity,
      existing?.activity_json,
    ),
    branch_id: branchId,
    profile_id: selectedProfile?.id ?? null,
    working_day_id: dayForSale,
    shift_id: shiftId,
    origin,
    status,
    sale_type: saleType.code,
    delivery_company: company,
    business_date: date,
    tax_mode: quote.mode,
    tax_rate_bps: quote.tax_rate_bps,
    tax_rule_json: quote.rule ? JSON.stringify(quote.rule) : null,
    bill_discount_json: quote.bill_discount
      ? JSON.stringify(quote.bill_discount)
      : null,
    ...Object.fromEntries(
      Object.entries(quote.totals).filter(
        ([key]) => !["payable_minor"].includes(key),
      ),
    ),
    customer_id: customer.id,
    customer_name: customer.name,
    table_id: table?.id ?? null,
    table_code: table?.code ?? null,
    table_label: table?.label ?? null,
    guest_cover:
      body.guest_cover == null
        ? null
        : integer(body.guest_cover, "guests", 1, 1000),
    note: optionalText(body.note, "note", 500),
    receipt_json: JSON.stringify({
      ...(quote.saved?.receipt ?? {}),
      tax_rule_id: quote.rule?.id ?? null,
      apply_tax: quote.mode !== "disabled",
      created_by_name:
        quote.saved?.receipt.created_by_name ?? identity.display_name,
      business_name: identity.business_name,
      branch_name: profile.branch_name,
      profile_name: selectedProfile?.name ?? null,
      source: origin,
    }),
    revision: (existing?.revision ?? 0) + 1,
    updated_at: now,
    updated_by: identity.user_id,
    settled_at: isPaid ? (existing?.settled_at ?? now) : null,
    settled_by: isPaid ? (existing?.settled_by ?? identity.user_id) : null,
  };
  const guard: Guard = {
    query: existing
      ? "EXISTS(SELECT 1 FROM sales WHERE id=? AND business_id=? AND revision=? AND status=?)"
      : "1",
    params: existing
      ? [id, businessId, existing.revision, existing.status]
      : [],
  };
  guardSaleTypes(guard, businessId, saleType.json);
  if (selectedProfile) {
    guard.query +=
      " AND EXISTS(SELECT 1 FROM pos_profiles WHERE id=? AND business_id=? AND branch_id=? AND version=? AND is_active=1)";
    guard.params.push(
      selectedProfile.id,
      businessId,
      branchId,
      selectedProfile.version,
    );
  }
  if (dayForSale) {
    guard.query +=
      " AND EXISTS(SELECT 1 FROM working_days WHERE id=? AND business_id=? AND branch_id=? AND (closed_at IS NULL OR id=?))";
    guard.params.push(
      dayForSale,
      businessId,
      branchId,
      existing?.working_day_id ?? null,
    );
  }
  if (shiftId) {
    guard.query +=
      " AND EXISTS(SELECT 1 FROM cashier_shifts WHERE id=? AND business_id=? AND branch_id=? AND (closed_at IS NULL OR id=?))";
    guard.params.push(
      shiftId,
      businessId,
      branchId,
      existing?.shift_id ?? null,
    );
  }
  guard.query +=
    " AND EXISTS(SELECT 1 FROM pos_customers WHERE id=? AND business_id=? AND name=?)";
  guard.params.push(customer.id, businessId, customer.name);
  const numbering = await prepareAdminSaleNumber(
    context,
    body,
    existing,
    date,
    id,
    command.key,
    guard,
  );
  values.document_series_id = numbering.document_series_id;
  values.document_number = numbering.document_number;
  const commissionInputs = list(body.lines, "lines", 60).map(object);
  const commissionWrites = await planSaleCommissions(
    context,
    guard,
    id,
    quote.lines.map((line, index) => {
      const previous = quote.saved?.lines.find(
        (old) => old.line_key === line.line_key,
      );
      const supplied = commissionInputs[index].commissions;
      return {
        key: line.line_key,
        productId: line.product_id,
        sourceId: previous?.id,
        replacedProduct: Boolean(
          previous && previous.product_id !== line.product_id,
        ),
        commissions:
          supplied === undefined
            ? previous && previous.product_id !== line.product_id
              ? []
              : undefined
            : list(supplied, "commissions", 100).map((raw) => {
                const commission = object(raw);
                return {
                  ...commission,
                  duration_min:
                    commission.duration_min ?? line.service_duration_min,
                };
              }),
      };
    }),
    isPaid,
  );
  const writes: D1PreparedStatement[] = [...numbering.before];
  if (existing)
    writes.push(
      sql(
        db,
        `UPDATE sales SET ${Object.keys(values)
          .map((key) => key + "=?")
          .join(",")} WHERE id=? AND business_id=?`,
        ...Object.values(values),
        id,
        businessId,
      ),
    );
  else {
    writes.push(
      insert(db, "sales", {
        id,
        created_source: "admin",
        business_id: businessId,
        currency: identity.currency,
        secondary_exchange_rate: posExchangeRateString(
          identity.secondary_exchange_rate,
        ),
        created_at: now,
        created_by: identity.user_id,
        ...values,
      }),
    );
  }
  writes.push(...numbering.after);
  const keys = JSON.stringify(quote.lines.map((line) => line.line_key));
  writes.push(
    sql(
      db,
      "UPDATE sale_products SET line_number=-rowid,status='void',void_reason=COALESCE(void_reason,'Removed in Admin Control') WHERE sale_id=? AND status<>'void' AND (line_key IS NULL OR line_key NOT IN(SELECT value FROM json_each(?)))",
      id,
      keys,
    ),
  );
  writes.push(
    sql(
      db,
      "UPDATE sale_products SET line_number=-rowid WHERE sale_id=? AND status<>'void'",
      id,
    ),
  );
  quote.lines.forEach((line, index) => {
    const previous = quote.saved?.lines.find(
      (old) => old.line_key === line.line_key,
    );
    const { modifiers, ...fields } = line;
    const entry = {
      ...fields,
      is_free: Number(line.is_free),
      id: previous?.id ?? line.id,
      sale_id: id,
      line_number: index + 1,
      modifiers_json: JSON.stringify(modifiers),
      status:
        status === "paid"
          ? "paid"
          : status === "submitted"
            ? "submitted"
            : "new",
      ordered_at: previous?.ordered_at ?? now,
      ordered_by: previous?.ordered_by ?? identity.user_id,
      ordered_by_name: previous?.ordered_by_name ?? identity.display_name,
      order_session: previous?.order_session ?? newId("order"),
    };
    const fieldsToSave = Object.keys(entry);
    writes.push(
      sql(
        db,
        `INSERT INTO sale_products(${fieldsToSave.join(",")}) VALUES(${fieldsToSave.map(() => "?").join(",")})
      ON CONFLICT(sale_id,line_key) DO UPDATE SET ${fieldsToSave
        .filter((key) => !["id", "sale_id"].includes(key))
        .map((key) => key + "=excluded." + key)
        .join(",")}`,
        ...Object.values(entry),
      ),
    );
  });
  writes.push(...commissionWrites);
  quote.payments.forEach((payment) => {
    const values = { ...payment, sale_id: id };
    writes.push(
      sql(
        db,
        `INSERT INTO sale_payments(${Object.keys(values).join(",")},line_number)
      SELECT ${Object.keys(values)
        .map(() => "?")
        .join(
          ",",
        )},COALESCE(MAX(line_number),0)+1 FROM sale_payments WHERE sale_id=?`,
        ...Object.values(values),
        id,
      ),
    );
  });
  if (shiftId)
    writes.push(
      sql(
        db,
        "UPDATE cashier_shifts SET activity_revision=activity_revision+1 WHERE id=?",
        shiftId,
      ),
    );
  const replay = await command.commit(existing ? 200 : 201, guard, writes, id);
  return {
    id: replay ? String(((await replay.json()) as { id: string }).id) : id,
    status: replay?.status ?? (existing ? 200 : 201),
  };
}
