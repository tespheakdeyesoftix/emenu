import type { PosTaxRule } from "../../../shared/posProfile";
import { issueDocuments } from "./posDocumentNumbers";
import { lineGross, saleLineTotals } from "./posApiCatalog";
import {
  conflict, integer, invalid, list, MAX_AMOUNT, missing, newId, object,
  recordId, sql, type Command, type Guard, type PosContext,
} from "./posApiCore";
import {
  amountColumns, assertExpectedContext, billDiscountBase, discountedSaleAmounts, findSale, useSubmittedBusinessDate,
  openSaleGuard, type BillDiscount, type Sale,
} from "./posApiSales";
import { openGuard, operatingContext } from "./posApiShifts";
import { saleProductCommissionsJson } from "./saleCommissionStorage";
import { guardServiceTiming, serviceTimingsJson } from "./saleServiceTiming";

type SplitLine = ReturnType<typeof saleLineTotals> & {
  id: string;
  line_number: number;
  line_key: string;
  quantity: number;
  unit_price_minor: number;
  discount_bps: number | null;
  allow_discount: number;
  modifiers_json: string;
  commissions_json?: string;
  timings_json?: string;
  service_duration_min?: number | null;
};
type SplitPart = { id: string; quantities: number[]; total?: number };
type Original = {
  lines: SplitLine[];
  discount: string | null;
  guests: number | null;
  amounts: Record<typeof amountColumns[number], number>;
  rounding: number;
};
const lineColumns = [
  "id", "sale_id", "line_number", "line_key", "product_id", "revenue_group", "product_code",
  "product_name", "category_id", "category_name", "portion_id", "portion_name", "service_duration_min", "price_list_id", "modifiers_json",
  "quantity", "unit_price_minor", ...amountColumns, "note", "price_change_reason",
  "free_reason", "base_price_override_minor", "is_free", "discount_bps",
  "discount_note", "allow_discount", "status", "order_session", "ordered_at", "ordered_by", "ordered_by_name",
];

const valueOf = (name: string) => `json_extract(value,'$.${name}')`;
const sum = (numbers: number[]) => numbers.reduce((total, value) => total + value, 0);

function divide(amount: number, weights: number[]) {
  const total = sum(weights);
  if (total === 0) return weights.map((_, index) => index === 0 ? amount : 0);
  const divisor = BigInt(total);
  const factor = 2n * BigInt(amount);
  let running = 0;
  let previous = 0;
  return weights.map(weight => {
    running += weight;
    const next = Number((factor * BigInt(running) + divisor) / (2n * divisor));
    const share = next - previous;
    previous = next;
    return share;
  });
}

function priceParts(sale: Sale, lines: SplitLine[], parts: SplitPart[]) {
  const rule: PosTaxRule | null = JSON.parse(sale.tax_rule_json ?? "null");
  const price = (line: SplitLine, quantity: number, discount: number) =>
    saleLineTotals(lineGross(line.unit_price_minor, quantity), sale.tax_mode,
      sale.tax_rate_bps, rule, discount, line.discount_bps);
  const portions: SplitLine[][] = parts.map(() => []);
  for (const [index, line] of lines.entries()) {
    const counts = parts.map(part => part.quantities[index]);
    if (sum(counts) !== Math.round(line.quantity * 1000)) {
      conflict("The submitted quantities changed", "BILL_CHANGED");
    }
    const weights = counts.map(count => count === 0 ? 0 : price(line, count / 1000, 0).subtotal_minor);
    const discounts = divide(line.discount_bps == null ? Math.min(line.discount_minor, sum(weights)) : 0, weights);
    // A running or completed service stays on one bill if its quantity is split.
    const timingPart = parts.findIndex((part, index) => part.id === sale.id && counts[index] > 0);
    const retainedTiming = timingPart === -1 ? counts.findIndex(count => count > 0) : timingPart;
    for (const [part, count] of counts.entries()) {
      if (count === 0) continue;
      const quantity = count / 1000;
      portions[part].push({
        ...line, ...price(line, quantity, discounts[part]),
        timings_json: part === retainedTiming ? line.timings_json : undefined,
        id: part === 0 ? line.id : newId("posl"),
        quantity, line_number: portions[part].length + 1,
      });
    }
  }
  const discount: BillDiscount | null = JSON.parse(sale.bill_discount_json ?? "null");
  const weights = portions.map(rows => sum(rows.map(billDiscountBase)));
  const fixedAmount = discount && "amount_minor" in discount
    ? Math.min(discount.amount_minor, sum(lines.map(billDiscountBase)), sum(weights)) : 0;
  const fixed = divide(fixedAmount, weights);
  const discounts = portions.map((_, index) =>
    discount && "amount_minor" in discount
      ? fixed[index] > 0 ? { ...discount, amount_minor: fixed[index] } : null
      : discount,
  );
  const amounts = portions.map((rows, index) =>
    discountedSaleAmounts(rows, discounts[index], sale.tax_mode, sale.tax_rate_bps, rule));
  const totals = amounts.map(amount => amount.total_minor);
  const targets = sum(totals) === sale.total_minor ? totals : divide(sale.total_minor, totals);
  return parts.map((part, index) => {
    if (part.total !== undefined && targets[index] !== part.total) conflict("The split pricing changed", "PRICE_CHANGED");
    const count = sale.guest_cover ?? 0;
    const guests = Math.floor(count / parts.length) + (index < count % parts.length ? 1 : 0);
    return {
      id: part.id,
      guests: guests || null,
      discount: discounts[index] ? JSON.stringify(discounts[index]) : null,
      billDiscount: amounts[index].discount_minor - sum(portions[index].map(line => line.discount_minor)),
      rounding: targets[index] - totals[index],
      amounts: { ...amounts[index], total_minor: targets[index] },
      lines: portions[index].map(line => ({ ...line, sale_id: part.id })),
    };
  });
}

function updateRoot(
  context: PosContext, id: string, original: Original, group: string | null,
) {
  return sql(context.db, `UPDATE sales SET revision=revision+1, guest_cover=?, bill_discount_json=?,
    split_root_id=?, split_rounding_minor=?, ${amountColumns.map(key => `${key}=?`).join(",")},
    updated_at=?, updated_by=? WHERE id=?`,
    original.guests, original.discount, group, original.rounding,
    ...amountColumns.map(key => original.amounts[key]),
    context.now, context.identity.user_id, id);
}

function insertLines(context: PosContext, lines: SplitLine[]) {
  const serialized = JSON.stringify(lines.map(({ commissions_json, timings_json, ...line }) => line));
  const writes = [sql(context.db, `INSERT INTO sale_products(${lineColumns.join(",")})
    SELECT ${lineColumns.map(key => key === "allow_discount"
      ? `COALESCE(${valueOf(key)},(SELECT p.allow_discount FROM products p WHERE p.id=${valueOf("product_id")}),0)`
      : valueOf(key)).join(",")} FROM json_each(?)`, serialized)];
  const snapshots = lines.filter(line => line.commissions_json && line.commissions_json !== "[]");
  if (snapshots.length)
    writes.push(sql(context.db, `INSERT INTO sale_product_commission(business_id,branch_id,sale_product_id,employee_id,rate_type,rate_minor,duration_min,note)
      SELECT ?,?,l.id,c.value->>'employee_id',c.value->>'rate_type',
        c.value->>'rate',c.value->>'duration_min',c.value->>'note'
      FROM json_each(?) line JOIN json_each(line.value->>'commissions_json') c
      JOIN sale_products l ON l.id=line.value->>'id'`,
      context.identity.business_id, context.profile.branch_id,
      JSON.stringify(snapshots.map(({ id, commissions_json }) => ({ id, commissions_json })))));
  const timings = lines.filter(line => line.timings_json && line.timings_json !== "[]");
  if (timings.length)
    writes.push(sql(context.db, `INSERT INTO sale_service_timing
      (sale_product_id,employee_id,business_id,branch_id,service_started_at,planned_duration_min,service_completed_at)
      SELECT line.value->>'id', t.value->>'employee_id',t.value->>'business_id',t.value->>'branch_id',
        t.value->>'service_started_at',t.value->>'planned_duration_min',t.value->>'service_completed_at'
      FROM json_each(?) line JOIN json_each(line.value->>'timings_json') t`,
      JSON.stringify(timings.map(({id, timings_json}) => ({id, timings_json})))));
  return writes;
}

function reply(id: string, ids: string[]) {
  return { query: "SELECT ? AS value", params: [JSON.stringify({ id, bill_ids: ids })] };
}

type PricedPart = ReturnType<typeof priceParts>[number];

function insertSplitBills(context: PosContext, template: string, group: string | null, parts: PricedPart[]) {
  const copy = "sale_type,delivery_company,business_id,branch_id,profile_id,working_day_id,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,tax_rule_json,table_id,table_code,table_label,customer_id,customer_name,receipt_json,note,created_at,created_by".split(",");
  return sql(context.db, `INSERT INTO sales(id,${copy.join(",")},guest_cover,bill_discount_json,split_root_id,split_rounding_minor,
    updated_at,updated_by,additional_table_bill,${amountColumns.join(",")})
    SELECT ${valueOf("id")},${copy.map(key => `s.${key}`).join(",")},${valueOf("guests")},${valueOf("discount")},
      ?,${valueOf("rounding")},?,?,CASE WHEN s.table_id IS NULL THEN 0 ELSE 1 END,
      ${amountColumns.map(key => valueOf(`amounts.${key}`)).join(",")}
      FROM sales s, json_each(?) WHERE s.id=?`,
    group, context.now, context.identity.user_id,
    JSON.stringify(parts.map(({ lines: _, ...part }) => part)), template);
}

function combineParts(id: string, sale: Sale, portions: PricedPart[]): PricedPart {
  if (portions.length === 1) return portions[0];
  const lines = portions.flatMap(part => part.lines);
  const rule: PosTaxRule | null = JSON.parse(sale.tax_rule_json ?? "null");
  const discountAmount = sum(portions.map(part => part.billDiscount));
  const discounts: (BillDiscount | null)[] = portions.map(part => JSON.parse(part.discount ?? "null"));
  const rate = discounts[0];
  const itemDiscount = sum(lines.map(line => line.discount_minor));
  const amountsFor = (discount: BillDiscount | null) =>
    discountedSaleAmounts(lines, discount, sale.tax_mode, sale.tax_rate_bps, rule);
  const useRate = rate !== null && "percent_bps" in rate &&
    portions.every(part => part.discount === portions[0].discount) &&
    amountsFor(rate).discount_minor - itemDiscount === discountAmount;
  const notes = [...new Set(discounts.flatMap(discount => discount ? [discount.note] : []))].join(" / ").slice(0, 500);
  const discount = discountAmount === 0 ? null : useRate ? rate : { amount_minor: discountAmount, note: notes };
  const amounts = amountsFor(discount);
  const total = sum(portions.map(part => part.amounts.total_minor));
  const guests = sum(portions.map(part => part.guests ?? 0));
  return {
    id, guests: Math.min(1000, guests) || null,
    discount: discount ? JSON.stringify(discount) : null,
    billDiscount: amounts.discount_minor - itemDiscount,
    rounding: total - amounts.total_minor,
    amounts: { ...amounts, total_minor: total },
    lines: lines.map((line, index) => ({ ...line, line_number: index + 1 })),
  };
}

const submittedLines = (context: PosContext, id: string) => sql(context.db,
  `SELECT l.*,${saleProductCommissionsJson("l.id")} AS commissions_json,
    ${serviceTimingsJson("l.id")} AS timings_json
   FROM sale_products l
   WHERE l.sale_id=? AND l.status='submitted' ORDER BY l.line_number`, id,
).all<SplitLine>().then(result => result.results);

function numberSplitBills(context: PosContext, command: Command, date: string, added: PricedPart[]) {
  const claims = object(command.body.document_claims ?? {});
  return issueDocuments(context, "sale", date, added.map(part => ({ id: part.id, claim: claims[part.id] })));
}

async function saveTableSplit(
  context: PosContext, command: Command, current: Sale, guard: Guard, date: string,
) {
  const layout = object(command.body.table_split);
  const seed = recordId(layout.seed, "line key seed");
  if (seed.length > 70 || current.table_id === null) invalid("Choose bills on the same table");
  const references = list(layout.sources, "source bills", 50).map(object);
  const ids = references.map(ref => recordId(ref.id, "source bill"));
  if (ids.length < 2 || ids[0] !== current.id || new Set(ids).size !== ids.length) {
    invalid("Choose distinct source bills on the same table");
  }
  const sameTax = (bill: Sale) => bill.currency === current.currency &&
    (current.tax_rule_json != null
      ? bill.tax_rule_json === current.tax_rule_json
      : bill.tax_rule_json == null && bill.tax_mode === current.tax_mode && bill.tax_rate_bps === current.tax_rate_bps);
  const sources = await Promise.all(references.map(async (reference, index) => {
    const bill = index === 0 ? current : await findSale(context, ids[index]);
    if (!bill || bill.table_id !== current.table_id || bill.working_day_id !== current.working_day_id ||
        bill.status !== "submitted" || bill.total_minor !== reference.total_minor ||
        (reference.revision !== undefined && integer(reference.revision, "revision", 1) !== bill.revision)) {
      conflict("A table bill changed", "BILL_CHANGED");
    }
    if (!sameTax(bill)) conflict("Table bills must use the same currency and tax rule", "SPLIT_TAX_MISMATCH");
    const lines = await submittedLines(context, bill.id);
    const keys = list(reference.line_keys, "line keys", 60);
    if (lines.length === 0 || keys.length !== lines.length ||
        lines.some((line, index) => line.line_key !== keys[index])) {
      conflict("The submitted items changed", "BILL_CHANGED");
    }
    return { bill, lines };
  }));
  const columns = sum(sources.map(source => source.lines.length));
  const parts = list(layout.parts, "table bills", 50).map(raw => {
    const part = object(raw);
    const quantities = Array<number>(columns).fill(0);
    for (const item of list(part.items, "bill items", 60)) {
      const pair = list(item, "item quantity", 2);
      const column = integer(pair[0], "source item", 0, columns - 1);
      if (pair.length !== 2 || quantities[column] !== 0) invalid("Choose each source item once");
      quantities[column] = integer(pair[1], "quantity in thousandths", 1, 999000);
    }
    return { id: recordId(part.id, "bill id"), quantities, total: integer(part.total_minor, "bill total", 0) };
  });
  if (parts.length < sources.length || ids.some((id, index) => parts[index].id !== id) ||
      new Set(parts.map(part => part.id)).size !== parts.length) invalid("Choose distinct destination bills");
  if (!parts[0].quantities.some(units => units > 0))
    conflict("Keep an item on the original bill", "SPLIT_ORIGINAL_EMPTY");
  const allocations: PricedPart[][] = parts.map(() => []);
  const unchanged = sources.map(() => true);
  let offset = 0;
  for (const [origin, source] of sources.entries()) {
    const destinations: number[] = [];
    const rows: SplitPart[] = [];
    for (const [index, part] of parts.entries()) {
      const quantities = part.quantities.slice(offset, offset + source.lines.length);
      if (index < sources.length &&
          quantities.some((units, line) => units !== (origin === index ? Math.round(source.lines[line].quantity * 1000) : 0))) {
        unchanged[index] = false;
      }
      if (quantities.some(units => units > 0)) {
        destinations.push(index);
        rows.push({ id: part.id, quantities });
      }
    }
    if (rows.length === 0) invalid("Every submitted item must be assigned");
    for (const [index, part] of priceParts(source.bill, source.lines, rows).entries()) {
      const destination = destinations[index];
      let row = 0;
      part.lines = rows[index].quantities.flatMap((units, column) => {
        if (units === 0) return [];
        const line = part.lines[row++];
        return [{
          ...line,
          id: destination === origin ? source.lines[column].id : newId("posl"),
          line_key: destination === origin ? line.line_key : `${seed}_${offset + column}`,
        }];
      });
      allocations[destination].push(part);
    }
    offset += source.lines.length;
  }
  const kept: PricedPart[] = [], added: PricedPart[] = [], emptied: string[] = [];
  for (const [index, part] of parts.entries()) {
    const pieces = allocations[index];
    if (pieces.length === 0) {
      if (index >= sources.length || part.total !== 0) invalid("Only existing empty bills may be closed");
      emptied.push(part.id);
      continue;
    }
    const priced = combineParts(part.id, sources[index]?.bill ?? current, pieces);
    if (priced.amounts.total_minor !== part.total) conflict("The table bill pricing changed", "PRICE_CHANGED");
    if (index >= sources.length) added.push(priced);
    else if (!unchanged[index]) kept.push(priced);
  }
  guard.query += ` AND NOT EXISTS (SELECT 1 FROM json_each(?) expected WHERE NOT EXISTS (
    SELECT 1 FROM sales WHERE id=json_extract(expected.value,'$.id') AND
    revision=json_extract(expected.value,'$.revision') AND status='submitted'))`;
  guard.params.push(JSON.stringify(sources.map(({ bill }) => ({ id: bill.id, revision: bill.revision }))));
  guardServiceTiming(guard, sources.flatMap(source => source.lines));
  return command.commit(200, guard, [
    sql(context.db, `DELETE FROM sale_products WHERE status='submitted' AND sale_id IN
      (SELECT value FROM json_each(?))`, JSON.stringify(kept.map(part => part.id))),
    ...kept.map(part => updateRoot(context, part.id, part,
      sources.find(source => source.bill.id === part.id)!.bill.split_root_id)),
    insertSplitBills(context, current.id, null, added),
    numberSplitBills(context, command, date, added),
    ...insertLines(context, [...kept, ...added].flatMap(part => part.lines)),
    sql(context.db, `UPDATE sales SET status='cancelled',reason='Merged in table split',
      revision=revision+1,updated_at=?,updated_by=? WHERE id IN (SELECT value FROM json_each(?))`,
      context.now, context.identity.user_id, JSON.stringify(emptied)),
  ], reply(current.id, parts.filter(part => !emptied.includes(part.id)).map(part => part.id)));
}

async function restoreSplit(context: PosContext, command: Command, sale: Sale, guard: Guard) {
  const group = await sql(context.db,
    "SELECT original_json,manifest_json FROM pos_bill_splits WHERE root_id=?", sale.id,
  ).first<{ original_json: string; manifest_json: string }>();
  if (!group || sale.split_root_id !== sale.id) {
    conflict("One or more split bills have changed", "SPLIT_RESTORE_CHANGED");
  }
  const original: Original = JSON.parse(group.original_json);
  const manifest: { id: string; revision: number }[] = JSON.parse(group.manifest_json);
  const ids = manifest.map(part => part.id);
  const manifestJson = JSON.stringify(manifest);
  const check = await sql(context.db, `SELECT count(*) AS count FROM json_each(?) p
    JOIN sales s ON s.id=json_extract(p.value,'$.id') AND s.revision=json_extract(p.value,'$.revision')
    WHERE s.split_root_id=? AND s.status='submitted'`, manifestJson, sale.id).first<number>("count");
  if (check !== manifest.length) {
    conflict("One or more split bills have changed", "SPLIT_RESTORE_CHANGED");
  }
  guard.query += ` AND NOT EXISTS (SELECT 1 FROM json_each(?) p WHERE NOT EXISTS (
    SELECT 1 FROM sales s WHERE s.id=json_extract(p.value,'$.id') AND s.revision=json_extract(p.value,'$.revision')
    AND s.split_root_id=? AND s.status='submitted'))`;
  guard.params.push(manifestJson, sale.id);
  const splitLines = (await Promise.all(ids.map(id => submittedLines(context, id)))).flat();
  const timings = new Map<string, Map<string, Record<string, unknown>>>();
  for (const line of splitLines) {
    for (const timing of JSON.parse(line.timings_json ?? "[]") as Record<string, unknown>[]) {
      const employees = timings.get(line.line_key) ?? new Map();
      const employee = String(timing.employee_id);
      if (employees.has(employee))
        conflict("Separate service sessions on the split bills prevent restoring the original bill", "SPLIT_RESTORE_CHANGED");
      employees.set(employee, timing);
      timings.set(line.line_key, employees);
    }
  }
  guardServiceTiming(guard, splitLines);
  const restoredLines = original.lines.map(line => ({
    ...line, timings_json: JSON.stringify([...timings.get(line.line_key)?.values() ?? []]),
  }));
  return command.commit(200, guard, [
    sql(context.db, "DELETE FROM sale_products WHERE sale_id=? AND status='submitted'", sale.id),
    updateRoot(context, sale.id, original, null),
    ...insertLines(context, restoredLines),
    sql(context.db, `UPDATE sales SET status='cancelled',reason=?,revision=revision+1,updated_at=?,updated_by=?
      WHERE id IN (SELECT value FROM json_each(?))`,
      `Merged back into ${sale.id}`, context.now, context.identity.user_id, JSON.stringify(ids.slice(1))),
    sql(context.db, "DELETE FROM pos_bill_splits WHERE root_id=?", sale.id),
  ], reply(sale.id, [sale.id]));
}

export async function splitSale(context: PosContext, command: Command, id: string) {
  const sale = await findSale(context, id);
  if (!sale) missing("Sale");
  if (sale.status !== "submitted") conflict("Submit the order before splitting", "SPLIT_SUBMIT_REQUIRED");
  if (command.body.revision !== undefined && integer(command.body.revision, "revision", 1) !== sale.revision)
    conflict("The bill changed on another register", "BILL_CHANGED");
  const operating = await operatingContext(context);
  if (command.body.document_claims != null) useSubmittedBusinessDate(command.body, operating);
  assertExpectedContext(command.body, operating);
  if ((operating.day?.id ?? null) !== sale.working_day_id) {
    conflict("The bill belongs to a different working day", "BILL_WORKING_DAY_CHANGED");
  }
  const guard = openSaleGuard(openGuard(operating.day, operating.shift), sale, sale.revision);
  if (command.body.table_split !== undefined) return saveTableSplit(context, command, sale, guard, operating.businessDate);
  if (command.body.restore === true) return restoreSplit(context, command, sale, guard);
  if (command.body.split_root_id !== undefined && command.body.split_root_id !== sale.split_root_id) {
    conflict("The split bills changed", "BILL_CHANGED");
  }
  const groupId = sale.split_root_id ?? id;
  const total = integer(command.body.expected_total_minor, "expected total", 0);
  if (total !== sale.total_minor) conflict("The bill total changed", "BILL_CHANGED");
  const lines = await submittedLines(context, id);
  guardServiceTiming(guard, lines);
  const keys = list(command.body.line_keys, "line keys", 60);
  if (!lines.length || keys.length !== lines.length || lines.some((line, index) => line.line_key !== keys[index])) {
    conflict("The bill items changed", "BILL_CHANGED");
  }
  const parts = list(command.body.parts, "split bills", 50).map(raw => {
    const part = object(raw);
    const quantities = list(part.quantities, "quantities", 60)
      .map(q => integer(q, "quantity in thousandths", 0, 999000));
    if (quantities.length !== lines.length || quantities.every(q => q === 0)) invalid("Each bill needs items");
    return { id: recordId(part.id, "bill id"), quantities, total: integer(part.total_minor, "bill total", 0, MAX_AMOUNT) };
  });
  const ids = parts.map(part => part.id);
  if (parts.length < 2 || ids[0] !== id || new Set(ids).size !== ids.length) invalid("Choose distinct split bills");
  const priced = priceParts(sale, lines, parts);
  let saveGroup: D1PreparedStatement;
  if (sale.split_root_id == null) {
    const original: Original = {
      lines, discount: sale.bill_discount_json, guests: sale.guest_cover,
      amounts: Object.fromEntries(amountColumns.map(key => [key, (sale as unknown as Record<string, number>)[key]])) as Original["amounts"],
      rounding: sale.split_rounding_minor,
    };
    const manifest = ids.map((part, index) => ({ id: part, revision: index === 0 ? sale.revision + 1 : 1 }));
    saveGroup = sql(context.db, "INSERT INTO pos_bill_splits(root_id,original_json,manifest_json) VALUES(?,?,?)",
      groupId, JSON.stringify(original), JSON.stringify(manifest));
  } else {
    const previous = await sql(context.db,
      "SELECT manifest_json FROM pos_bill_splits WHERE root_id=?", groupId,
    ).first<string>("manifest_json");
    const manifest: { id: string; revision: number }[] = JSON.parse(previous ?? "[]");
    const source = manifest.find(part => part.id === id);
    if (!source || ids.slice(1).some(part => manifest.some(member => member.id === part))) {
      conflict("The split bills changed", "BILL_CHANGED");
    }
    // An edited bill stays ineligible for restoring the original order.
    if (source.revision === sale.revision) source.revision++;
    manifest.push(...ids.slice(1).map(part => ({ id: part, revision: 1 })));
    guard.query += " AND EXISTS (SELECT 1 FROM pos_bill_splits WHERE root_id=? AND manifest_json=?)";
    guard.params.push(groupId, previous);
    saveGroup = sql(context.db, "UPDATE pos_bill_splits SET manifest_json=? WHERE root_id=?",
      JSON.stringify(manifest), groupId);
  }
  return command.commit(200, guard, [
    saveGroup,
    sql(context.db, `DELETE FROM sale_products WHERE sale_id=? AND status='submitted'`, id),
    updateRoot(context, id, priced[0], groupId),
    insertSplitBills(context, id, groupId, priced.slice(1)),
    numberSplitBills(context, command, operating.businessDate, priced.slice(1)),
    ...insertLines(context, priced.flatMap(part => part.lines)),
  ], reply(id, ids));
}
