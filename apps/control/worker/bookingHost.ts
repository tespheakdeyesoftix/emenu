import { storedBookingColors } from "../../../shared/bookingAppearance";
import { validQuoteQuantity, validQuotePrice, quoteUnitPrice, quoteAmounts } from "../../../shared/bookingQuote";
import { priceListLocalNow, resolvePriceList, type Env } from "./index";
import { readAdminTablePlanImage } from "./posAdminTablePlan";
import { cachedJson, catalogKey, catalogScheduleWindow } from "./catalogCache";
import { bookingBranches, bookingTableDirectory } from "./bookingOptions";
import { bookingResultRevision, cachedBookingResult, type BookingResultScope } from "./bookingResultCache";
import { branchScopeKey } from "./branchAccess";
import {
  bookingEnabled,
  bookingPolicyJoins,
  bookingHash,
} from "./bookingSettings";
import {
  localInstant,
  servicePeriod,
  type ServiceHours,
} from "./bookingServiceTime";
import { bookingParty, bookingPhone, validBookingDate } from "../../../shared/booking";
import {
  hostStatuses,
  type HostBooking,
  type HostStatus,
  type QuoteLine,
  type BookingCatalogItem,
  type BookingSaleReference,
  type BookingModifierGroup,
  type OverviewBooking,
  type BookingOverview,
  type BookingReportRow,
  type BookingTransactionPage,
  type BookingTransactionRow,
} from "../../../shared/bookingHost";
import { activeCatalogNodes, priceMinor } from "./posApiCatalog";
import { captureWebhook } from "./webhookEvents";
import { scheduleBranchWebhooks } from "./webhookDelivery";
import { deliverTelegramNotifications } from "./telegramNotifications";
import { deliverBookingAlert } from "./bookingTelegram";

export const expectedBookingsSql = "b.status NOT IN ('cancelled','declined','no_show')";

export class BookingProblem extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}
export function fail(status: number, message: string): never {
  throw new BookingProblem(status, message);
}
export function reply(data: unknown, status = 200) {
  return Response.json(data, {
    status,
    headers: { "cache-control": "no-store" },
  });
}
export function problem(e: unknown) {
  if (e instanceof BookingProblem) return reply({ error: e.message }, e.status);
  const message = String(e);
  if (
    /BOOKING_TABLE_CONFLICT|BOOKING_INVALID_TABLE|UNIQUE constraint failed|BOOKING_OCCUPIED/.test(
      message,
    )
  )
    return reply(
      {
        error:
          "The selected table or booking is no longer available. Reload the schedule.",
      },
      409,
    );
  throw e;
}
const tableConflict = `EXISTS(SELECT 1 FROM booking_tables a JOIN booking_holds other ON other.assigned_table=a.table_id
 WHERE a.booking_id=b.id AND other.id<>b.id AND b.status IN ('requested','confirmed','checked_in')
 AND b.arrival_at<coalesce(other.release_at,'9999') AND other.arrival_at<coalesce(b.release_at,'9999'))`;
export const hostColumns = `b.id,b.branch_id AS branchId,br.name AS branchName,b.source,b.arrival_date AS arrivalDate,b.arrival_time AS arrivalTime,
 b.arrival_at AS arrivalAt,b.guest_name AS guestName,b.guest_phone AS guestPhone,b.status,b.pax,b.adults,b.children,b.revision,b.table_id AS tableId,
 b.extra_tables_json AS extraTables,b.quote_json AS quote,b.internal_note AS internalNote,b.note,b.preference,b.preference_text AS preferenceText,
 b.estimate_at AS estimateAt,b.release_at AS releaseAt,b.checked_in_at AS checkedInAt,b.checked_out_at AS checkedOutAt,
 b.sale_id AS saleId,b.created_at AS createdAt,${tableConflict} AS tableConflict,
 b.terms_text AS termsText,b.terms_accepted_at AS termsAcceptedAt,(b.checkin_key IS NOT NULL AND b.status='confirmed') AS checkinPending`;
export const hostJoin =
  " FROM bookings b JOIN branches br ON br.id=b.branch_id AND br.business_id=b.business_id ";
type Row = Omit<HostBooking, "extraTables" | "quote"> & {
  extraTables: string;
  quote: string;
};
export function decode(row: Row): HostBooking {
  return {
    ...row,
    checkinPending: Boolean(row.checkinPending),
    tableConflict: Boolean(row.tableConflict),
    extraTables: JSON.parse(row.extraTables),
    quote: JSON.parse(row.quote),
  };
}
export async function readHost(
  db: D1Database,
  business: string,
  id: string,
  branch?: string,
) {
  const row = await db
    .prepare(
      "SELECT " +
        hostColumns +
        hostJoin +
        "WHERE b.business_id=? AND b.id=? AND (? IS NULL OR b.branch_id=?)",
    )
    .bind(business, id, branch ?? null, branch ?? null)
    .first<Row>();
  return row ? decode(row) : fail(404, "Booking not found");
}
const branchResourceFields = `b.timezone,b.currency,b.business_hours_json AS hours,settings.slot_minutes AS slotMinutes,
  b.menu_cache_version,b.pricing_mode,b.default_price_list_id,br.table_options_token`;
type BranchResourceSettings = {
  timezone: string;
  currency: "USD" | "KHR";
  menu_cache_version: number;
  pricing_mode: string;
  default_price_list_id: string | null;
  table_options_token: string | null;
  hours: string;
  slotMinutes: number | null;
};

export async function branchPolicy(
  db: D1Database,
  business: string,
  branch: string,
) {
  const row = await db
    .prepare(
      `SELECT ${branchResourceFields},
 settings.min_pax AS minPax,settings.max_pax AS maxPax,(${bookingEnabled} AND br.is_active=1 AND bs.enabled=1) AS enabled
 FROM businesses b ${bookingPolicyJoins} JOIN branches br ON br.business_id=b.id
 LEFT JOIN branch_booking_settings bs ON bs.business_id=b.id AND bs.branch_id=br.id WHERE b.id=? AND br.id=?`,
    )
    .bind(business, branch)
    .first<BranchResourceSettings & {
      enabled: number;
      minPax: number;
      maxPax: number;
    }>();
  return row ?? fail(404, "Branch not found");
}
async function catalog(
  env: Env,
  business: string,
  branch: string,
  policy: BranchResourceSettings,
  productIds?: string[],
) {
  if (productIds && !productIds.length) return [];
  const db = env.DB;
  const now = policy.pricing_mode === "automatic" ? priceListLocalNow(policy.timezone) : undefined;
  const load = async () => {
    const prices = await resolvePriceList(env, business, policy.pricing_mode, policy.default_price_list_id, policy.timezone, now);
    return readBookingCatalog(db, business, branch, policy.currency, prices, productIds);
  };
  if (productIds) return load();
  const window = now ? await catalogScheduleWindow(env, business, policy.menu_cache_version, now) : "";
  const key = await catalogKey("booking-catalog-v4", [business, branch, policy.currency, policy.menu_cache_version,
    policy.pricing_mode, policy.default_price_list_id, policy.timezone, window]);
  return cachedJson(env.CATALOG_CACHE, key, load);
}

async function readBookingCatalog(db: D1Database, business: string, branch: string, currency: "USD" | "KHR",
  prices: { normalId: string; activeId: string }, productIds?: string[]) {
  const ids = productIds ? [JSON.stringify(productIds)] : [];
  const rows = await db
    .prepare(
      `SELECT product_id,target_key,price_amount FROM product_prices WHERE business_id=? AND price_list_id IN (?,?)
       ${productIds ? "AND product_id IN (SELECT value FROM json_each(?))" : ""} ORDER BY (price_list_id=?)`,
    )
    .bind(business, prices.normalId, prices.activeId, ...ids, prices.activeId)
    .all<{ product_id: string; target_key: string; price_amount: number }>();
  const amounts = new Map(
    rows.results.map((row) => [
      row.product_id + ":" + row.target_key,
      row.price_amount,
    ]),
  );

  const { results } = await db
    .prepare(
      `${activeCatalogNodes("menu")}
 SELECT m.id AS menuId,coalesce(nullif(m.name_en,''),nullif(m.name_km,''),m.slug) AS menuName,p.id AS productId,p.name AS productName,p.code AS productCode,p.unit,
 p.modifier_groups_json AS groupsJson,p.portions_json AS portions,p.price_cents AS price FROM active_nodes JOIN menus m ON m.id=active_nodes.id JOIN menu_products mp ON mp.menu_id=m.id AND mp.business_id=m.business_id
 JOIN products p ON p.id=mp.product_id AND p.business_id=mp.business_id AND p.is_available=1 AND p.is_active=1
 WHERE NOT EXISTS(SELECT 1 FROM menu_product_exclusions x WHERE x.business_id=mp.business_id AND x.menu_id=m.id AND x.product_id=p.id)
 ${productIds ? "AND mp.product_id IN (SELECT value FROM json_each(?2))" : ""}
 ORDER BY m.sort_order,p.sort_order,p.name`,
    )
    .bind(business, ...ids)
    .all<{
      menuId: string;
      menuName: string;
      productId: string;
      productName: string;
      productCode: string | null;
      unit: string | null;
      groupsJson: string;
      portions: string;
      price: number;
    }>();
  return results.flatMap(({ portions, price, groupsJson, productCode, unit, ...item }) => {
    type Label = { id: string; labelEn?: string; labelKm?: string; labelZh?: string };
    const name = (value: Label) => value.labelEn || value.labelKm || value.labelZh || value.id;
    const groups: (Label & { required: boolean; multiple: boolean; options: (Label & { priceCents?: number })[] })[] = JSON.parse(groupsJson || "[]");
    const modifierGroups: BookingModifierGroup[] = groups.map(group => ({
      id: group.id, name: name(group), required: !!group.required, multiple: !!group.multiple,
      options: group.options.map(option => ({ id: option.id, groupId: group.id, name: name(option),
        price: priceMinor(Number(option.priceCents || 0), currency) })),
    }));
    const choices: {
      id: string;
      label?: string;
      labelKm?: string;
      labelEn?: string;
      labelZh?: string;
      branchId?: string;
      unit?: string;
      priceCents?: number;
    }[] = JSON.parse(portions);
    return (
      choices.length ? choices : [{ id: "", label: "", priceCents: price }]
    )
      .filter((p) => !p.branchId || p.branchId === branch)
      .map((p) => ({
        ...item,
        ...(productCode ? { productCode } : {}),
        ...(p.unit || unit ? { unit: p.unit || unit! } : {}),
        modifierGroups,
        portionId: p.id,
        portionName: p.label || p.labelEn || p.labelKm || p.labelZh || p.id,
        unitPrice: priceMinor(
          Number(
            amounts.get(item.productId + ":" + (p.id || "base")) ??
              p.priceCents ??
              price,
          ),
          currency,
        ),
        currency,
        quantity: 1,
        note: "",
      }));
  });
}
export async function resources(
  env: Env,
  business: string,
  branch: string,
  withCatalog: boolean,
  canViewSales: boolean,
  withOccupancy = true,
) {
  const db = env.DB;
  const policy = await db.prepare(`SELECT ${branchResourceFields}
    FROM branches br JOIN businesses b ON b.id=br.business_id
    LEFT JOIN business_booking_settings settings ON settings.business_id=b.id
    WHERE br.business_id=? AND br.id=?`).bind(business, branch).first<BranchResourceSettings>()
    ?? fail(404, "Branch not found");
  const openStatuses = "('open','submitted','bill_requested')";
  const openTables = `FROM sales WHERE business_id=? AND branch_id=? AND table_id IS NOT NULL AND status IN ${openStatuses}`;
  const [directory, items, bills] = await Promise.all([
    bookingTableDirectory(env, business, branch, policy.table_options_token),
    withCatalog
      ? catalog(env, business, branch, policy)
      : Promise.resolve([]),
    withOccupancy ? db.prepare(canViewSales
      ? `SELECT table_id AS tableId,id,document_number ${openTables} ORDER BY julianday(created_at),id`
      : `SELECT DISTINCT table_id AS tableId ${openTables}`)
      .bind(business, branch).all<{ tableId: string; id?: string; document_number?: string | null }>() : null,
  ]);
  const byTable = new Map<string, BookingSaleReference[]>();
  for (const row of bills?.results ?? []) {
    const rows = byTable.get(row.tableId) ?? [];
    if (row.id !== undefined) rows.push({ id: row.id, document_number: row.document_number ?? null });
    byTable.set(row.tableId, rows);
  }
  return {
    tables: directory.tables.map(table => {
      const openBills = byTable.get(table.id);
      return { ...table, occupied: Number(!!openBills), ...(canViewSales && openBills ? { openBills } : {}) };
    }),
    groups: directory.groups,
    catalog: items,
    slotMinutes: policy.slotMinutes || 30,
    hours: JSON.parse(policy.hours) as ServiceHours[],
  };
}

async function overview(db: D1Database, business: string, branch: string | null, today: string, cache: BookingResultScope): Promise<BookingOverview> {
  const scope = hostJoin + "WHERE b.business_id=?" + (branch ? " AND b.branch_id=?" : "");
  const args = branch ? [business, branch] : [business];
  const columns = "SELECT b.id,b.guest_name AS guestName,b.guest_phone AS guestPhone,b.arrival_date AS arrivalDate,b.arrival_time AS arrivalTime,b.pax,b.status,br.name AS branchName,b.created_at AS createdAt";
  const now = new Date().toISOString();
  const [summary, candidates] = await Promise.all([
    cachedBookingResult(cache, ["overview-summary", today], async () => {
      const [counts, recent] = await db.batch([
        db.prepare("SELECT count(*) AS bookings,count(CASE WHEN b.status IN ('checked_in','checked_out') THEN 1 END) AS checkedIn,count(CASE WHEN b.status='no_show' THEN 1 END) AS noShows,count(CASE WHEN b.status='cancelled' THEN 1 END) AS cancelled" + scope + " AND b.arrival_date BETWEEN ? AND ?").bind(...args, today.slice(0, 7) + "-01", today),
        db.prepare(columns + scope + " ORDER BY b.created_at DESC,b.rowid DESC LIMIT 8").bind(...args),
      ]);
      return { month: counts.results[0] as BookingOverview["month"], recent: recent.results as OverviewBooking[] };
    }),
    // Keep a few more arrivals than the eight displayed so most clock changes
    // can advance the list without reading bookings or recalculating totals.
    cachedBookingResult(cache, ["overview-upcoming"], async () => {
      const { results } = await db.prepare(columns + ",b.arrival_at AS arrivalAt" + scope +
        " AND b.arrival_at>=? AND b.status IN ('requested','confirmed') ORDER BY b.arrival_at,b.id LIMIT 33")
        .bind(...args, now).all<OverviewBooking & { arrivalAt: string }>();
      return results;
    }, rows => rows.length < 33 ? Infinity : Date.parse(rows[25].arrivalAt) + 1),
  ]);
  return { ...summary, upcoming: candidates.filter(row => row.arrivalAt >= now).slice(0, 8).map(({ arrivalAt, ...row }) => row) };
}

export async function listing(
  db: D1Database,
  business: string,
  q: URLSearchParams,
  cache?: BookingResultScope,
) {
  const filters = ["b.business_id=?"],
    args: (string | number)[] = [business];
  for (const [key, column] of [
    ["branchId", "b.branch_id"],
    ["from", "b.arrival_date"],
    ["to", "b.arrival_date"],
    ["status", "b.status"],
    ["source", "b.source"],
  ]) {
    const val = q.get(key);
    if (!val) continue;
    if ((key === "from" || key === "to") && !validBookingDate(val))
      fail(400, "Invalid date");
    filters.push(
      column + (key === "from" ? ">=" : key === "to" ? "<=" : "=") + "?",
    );
    args.push(val);
  }
  if (q.get("metric") === "expected")
    filters.push(expectedBookingsSql);
  const search = q.get("search")?.trim();
  if (search) {
    filters.push(
      "(instr(lower(b.guest_name),lower(?)) OR instr(b.guest_phone,?) OR instr(lower(b.id),lower(?)))",
    );
    args.push(search, search, search);
  }
  if (q.get("assigned") === "no") filters.push("b.table_id IS NULL");
  if (q.get("assigned") === "yes") filters.push("b.table_id IS NOT NULL");
  if (q.get("board")) {
    const day = q.get("board")!;
    if (!validBookingDate(day)) fail(400, "Invalid board date");
    if (q.get("view") === "overview") {
      filters.push("(b.arrival_date=? OR b.status='checked_in')");
      args.push(day);
    } else {
      filters.push(
        "(b.arrival_date=? OR (b.status IN ('requested','confirmed','checked_in') AND b.table_id IS NOT NULL AND (b.release_at IS NULL OR b.release_at>=? OR b.status='checked_in')))",
      );
      args.push(
        day,
        new Date(Date.parse(day + "T00:00Z") - 86400000).toISOString(),
      );
      if (q.get("view") === "calendar") {
        filters.push("b.arrival_date<=?");
        args.push(day);
      }
    }
  }
  const page = Number(q.get("page") || 1);
  if (!Number.isSafeInteger(page) || page < 1 || page > 100000)
    fail(400, "Invalid page");
  const countRequested = q.get("includeTotal") === "1";
  const overdue = q.get("metric") === "overdue";
  const result = await cachedBookingResult(cache, ["listing", filters, args, overdue, countRequested, page], async () => {
    const where = hostJoin + "WHERE " + filters.join(" AND ");
    const cutoff = new Date().toISOString();
    const due = "julianday(b.estimate_at)<=julianday(?)";
    const rows = db.prepare("SELECT " + hostColumns + where + (overdue ? " AND " + due : "") +
      " ORDER BY b.arrival_date,b.arrival_time,b.id LIMIT 101 OFFSET ?")
      .bind(...args, ...(overdue ? [cutoff] : []), (page - 1) * 100);
    const statements = [rows];
    if (overdue) {
      // Count and find the next matching checkout in the same filtered scan.
      statements.push(db.prepare("SELECT count(*) FILTER (WHERE " + due + ") AS total," +
        " strftime('%Y-%m-%dT%H:%M:%fZ',min(julianday(b.estimate_at)) FILTER (WHERE julianday(b.estimate_at)>julianday(?))) AS nextDue" + where)
        .bind(cutoff, cutoff, ...args));
    } else if (countRequested) {
      statements.push(db.prepare("SELECT count(*) AS total" + where).bind(...args));
    }
    const [list, counts] = await db.batch<Row & { total: number; nextDue?: string | null }>(statements);
    return {
      ...(countRequested ? { total: counts.results[0].total } : {}),
      bookings: list.results.slice(0, 100).map(decode),
      hasMore: list.results.length > 100,
      nextDue: counts?.results[0]?.nextDue,
    };
  }, value => value.nextDue ? Date.parse(value.nextDue) : Infinity);
  const { nextDue, ...pageResult } = result;
  return pageResult;
}

async function bookingReport(db: D1Database, business: string, q: URLSearchParams, cache: BookingResultScope) {
  const from = q.get("from"), to = q.get("to"), branch = q.get("branchId");
  if (!from || !to || !validBookingDate(from) || !validBookingDate(to)) fail(400, "Invalid report dates");
  return cachedBookingResult(cache, ["report", from, to], async () => {
    const { results } = await db.prepare(`SELECT b.arrival_date AS arrivalDate,b.status,count(*) AS bookings,
      sum(b.pax) AS guests,max(${tableConflict}) AS hasConflict FROM bookings b
      WHERE b.business_id=? ${branch ? "AND b.branch_id=?" : ""} AND b.arrival_date BETWEEN ? AND ?
      GROUP BY b.arrival_date,b.status ORDER BY b.arrival_date,b.status`)
      .bind(business, ...(branch ? [branch] : []), from, to).all<BookingReportRow>();
    return { report: results };
  });
}

async function bookingTransactions(
  db: D1Database,
  business: string,
  q: URLSearchParams,
  cache: BookingResultScope,
): Promise<BookingTransactionPage> {
  const from = q.get("from"), to = q.get("to"), branch = q.get("branchId");
  if (!from || !to || !validBookingDate(from) || !validBookingDate(to) || from > to)
    fail(400, "Invalid report dates");

  const after = q.get("after")?.split("|");
  if (
    after &&
    (after.length !== 3 ||
      !validBookingDate(after[0]) ||
      !/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(after[1]) ||
      !/^BK-[A-F0-9]{16}$/.test(after[2]))
  ) fail(400, "Invalid report cursor");

  const pageSize = 500;
  const page = await cachedBookingResult(cache, ["booking-transactions-v2", from, to, after], async () => {
    const { results } = await db.prepare(
      `SELECT b.id,br.name AS branchName,b.arrival_date AS arrivalDate,
        b.arrival_time AS arrivalTime,b.guest_name AS guestName,b.guest_phone AS guestPhone,
        b.status,b.pax,b.adults,b.children,
        ${tableConflict} AS tableConflict${hostJoin}
        WHERE b.business_id=? AND b.arrival_date BETWEEN ? AND ?
        ${branch ? "AND b.branch_id=?" : ""}
        ${after ? "AND (b.arrival_date,b.arrival_time,b.id)>(?,?,?)" : ""}
        ORDER BY b.arrival_date,b.arrival_time,b.id LIMIT ?`,
    ).bind(business, from, to, ...(branch ? [branch] : []), ...(after ?? []), pageSize + 1)
      .all<BookingTransactionRow>();
    const report = results.slice(0, pageSize).map(
      (row) => ({ ...row, tableConflict: Boolean(row.tableConflict) }),
    );
    const last = report.at(-1);
    const nextCursor = results.length > pageSize && last
      ? [last.arrivalDate, last.arrivalTime, last.id].join("|")
      : undefined;
    return { report, nextCursor };
  });
  return { ...page, revision: cache.revision };
}

function field(v: unknown, max: number, required = false) {
  if (typeof v !== "string" || v.trim().length > max || (required && !v.trim()))
    fail(400, "Invalid booking field");
  return v.trim();
}
function quoteItem(line: QuoteLine, catalog: BookingCatalogItem[], previous: QuoteLine[]): QuoteLine {
  if (!line || !validQuoteQuantity(line.quantity))
    fail(400, "Invalid item quantity");
  const same = (p: QuoteLine) => p.menuId === line.menuId && p.productId === line.productId && p.portionId === line.portionId;
  const choice = catalog.find(same);
  const selection = line.modifiers ?? [];
  if (!Array.isArray(selection) || selection.length > 100 || selection.some(m => !m || typeof m.id !== "string" || typeof m.groupId !== "string"))
    fail(400, "Invalid item modifiers");
  const key = (m: { id: string; groupId: string }) => JSON.stringify([m.groupId, m.id]);
  const ids = new Set(selection.map(key));
  if (ids.size !== selection.length) fail(400, "Duplicate modifier");
  const saved = previous.find(p => same(p) && (p.modifiers ?? []).length === ids.size && (p.modifiers ?? []).every(m => ids.has(key(m))));
  const product = saved ?? choice;
  if (!product) fail(400, "Product or portion unavailable");
  const modifiers = saved ? saved.modifiers ?? [] : (choice?.modifierGroups || []).flatMap(group => {
    const options = group.options.filter(option => ids.has(key(option)));
    if ((group.required && !options.length) || (!group.multiple && options.length > 1))
      fail(400, "Check modifier selections for " + group.name);
    return options;
  });
  if (modifiers.length !== ids.size) fail(400, "Modifier unavailable");
  const basePrice = product.basePrice ?? product.unitPrice;
  const priceOverride = line.priceOverride ?? null;
  if (priceOverride !== null && !validQuotePrice(priceOverride, product.currency))
    fail(400, "Invalid item price");
  if (line.isFree != null && typeof line.isFree !== "boolean") fail(400, "Invalid free item");
  const isFree = line.isFree === true;
  const unitPrice = quoteUnitPrice(priceOverride ?? basePrice, modifiers, isFree, product.currency);
  if (!quoteAmounts({ ...line, unitPrice, isFree, currency: product.currency })) fail(400, "Invalid booking item amount or discount");
  return { menuId: product.menuId, menuName: product.menuName, productId: product.productId, productName: product.productName,
    portionId: product.portionId, portionName: product.portionName, currency: product.currency,
    basePrice, priceOverride, modifiers, isFree, unitPrice, quantity: line.quantity, note: field(line.note ?? "", 300),
    ...(product.productCode ? { productCode: product.productCode } : {}),
    ...(product.unit ? { unit: product.unit } : {}),
    ...(line.discountMinor ? { discountMinor: line.discountMinor } : {}),
    ...(line.discountBps ? { discountBps: line.discountBps } : {}) };
}

function transitions(status: HostStatus): HostStatus[] {
  if (status === "requested") return ["confirmed", "declined", "cancelled"];
  if (status === "confirmed") return ["cancelled", "no_show"];
  return status === "checked_in" ? ["checked_out"] : [];
}

function canRevalidateSchedule(q: URLSearchParams) {
  const view = q.get("view");
  if (view !== "calendar" && view !== "tables" && view !== "overview") return false;
  // One validator covers every page of a complete board or calendar range.
  // Filtered lists have separate page entries, including time-bound overdue filters.
  const permitted = ["view", "board", "from", "to", "branchId", "page", "knownSchedule"];
  return [...q.keys()].every(name => permitted.includes(name)) &&
    !!(q.get("board") || (view === "calendar" && q.get("from") && q.get("to")));
}
async function scheduleRevision(business: string, actor: string, revision: string, q: URLSearchParams, permissionScope = "") {
  const query = new URLSearchParams(q);
  query.delete("page");
  query.delete("knownSchedule");
  query.sort();
  return catalogKey("booking-schedule-v1", [business, actor, revision, permissionScope, query.toString()]);
}

export async function hostWorkspace(
  request: Request,
  url: URL,
  env: Env,
  business: string,
  actor: string,
  manage: boolean,
  execution: ExecutionContext,
  canViewSales: boolean,
) {
  try {
    const db = env.DB,
      q = url.searchParams,
      path = url.pathname.replace("/api/admin/bookings/workspace", "");
    if (request.method === "GET") {
      const transactions = path === "/reports/transactions";
      if (!path || path === "/context" || path === "/reports" || transactions) {
        const schedule = !path && canRevalidateSchedule(q);
        const cacheResults = transactions || path === "/reports" || (!path && !["calendar", "tables"].includes(q.get("view") || ""));
        const [zone, revision] = await Promise.all([
          db.prepare("SELECT timezone,booking_settings_json AS preferences,booking_branches_token FROM businesses WHERE id=?")
            .bind(business)
            .first<{timezone:string;preferences:string;booking_branches_token:string|null}>(),
          schedule || cacheResults ? bookingResultRevision(db, business, q.get("branchId") || "") : undefined,
        ]);
        const scheduleTag = schedule && revision ? await scheduleRevision(business, actor, revision, q, branchScopeKey(db)) : undefined;
        const cache = { origin: url.origin, business, branch: q.get("branchId") || "", revision: cacheResults ? revision : undefined, permissionScope: branchScopeKey(db) };
        const unchanged = scheduleTag && (q.get("page") ?? "1") === "1" && q.get("knownSchedule") === scheduleTag;
        const [branches, report, summary, list] = await Promise.all([
          bookingBranches(env, business, zone?.booking_branches_token ?? null),
          transactions
            ? bookingTransactions(db, business, q, cache)
            : path === "/reports" ? bookingReport(db, business, q, cache) : undefined,
          !path && q.get("view") === "overview" && q.get("board") && Number(q.get("page") || 1) === 1
            ? overview(db, business, q.get("branchId"), q.get("board")!, cache) : undefined,
          !path ? (unchanged ? { unchanged: true } : listing(db, business, q, cache)) : undefined,
        ]);
        return reply({
          ...list,
          ...report,
          ...(summary ? { overview: summary } : {}),
          ...(scheduleTag ? { scheduleTag } : {}),
          branches,
          timezone: zone?.timezone,
          statusColors: storedBookingColors(zone?.preferences ?? null),
          canManage: manage,
        });
      }
      if (path === "/resources")
        return reply(
          await resources(
            env,
            business,
            q.get("branchId") || "",
            manage && q.get("catalog") === "1",
            canViewSales,
            q.get("occupancy") !== "0",
          ),
        );
      const image = path.match(/^\/floor\/([\w-]+)\/([0-9a-f]{64})$/);
      if (image)
        return readAdminTablePlanImage(env, business, image[1], image[2]);
      const booking = await readHost(db, business, path.slice(1));
      const [history, linkedSale] = await Promise.all([
        db.prepare(
          "SELECT h.id,h.at,COALESCE(u.display_name,h.actor) AS actor,h.source,h.before_json AS beforeJson,h.after_json AS afterJson FROM booking_history h LEFT JOIN users u ON u.id=replace(h.actor,'pos:','') WHERE h.booking_id=? ORDER BY h.id DESC",
        ).bind(booking.id).all(),
        canViewSales && booking.saleId
          ? db.prepare("SELECT id,document_number FROM sales WHERE id=? AND business_id=? AND branch_id=?")
              .bind(booking.saleId, business, booking.branchId).first<BookingSaleReference>()
          : null,
      ]);
      return reply({ booking: { ...booking, linkedSale }, history: history.results });
    }
    if (!manage) fail(403, "Manage Bookings permission required");
    const create = request.method === "POST" && !path;
    if (
      !create &&
      !(request.method === "PATCH" && /^\/BK-[A-F0-9]{16}$/.test(path))
    )
      fail(405, "Method not allowed");
    const input = await request
      .json<Record<string, unknown>>()
      .catch(() => fail(400, "Invalid booking"));
    if (!input || typeof input !== "object") fail(400, "Invalid booking");
    const old = create ? null : await readHost(db, business, path.slice(1));
    if (old && (input.revision !== old.revision || old.checkinPending))
      fail(409, "Booking changed or is being checked in. Reload.");
    const branch = old?.branchId ?? field(input.branchId, 100, true);
    const policy = await branchPolicy(db, business, branch);
    if (!policy.enabled) fail(403, "Bookings are disabled for this branch");
    const status = (input.status ?? old?.status ?? "requested") as HostStatus;
    if (
      !hostStatuses.includes(status) ||
      (old
        ? status !== old.status && !transitions(old.status).includes(status)
        : !["requested", "confirmed"].includes(status))
    )
      fail(400, "Invalid status transition");
    if (old && !["requested", "confirmed", "checked_in"].includes(old.status))
      fail(409, "This booking is closed");
    const data = { ...old, ...input };
    const arrivalDate = field(data.arrivalDate, 10, true),
      arrivalTime = field(data.arrivalTime, 5, true);
    const arrival = localInstant(arrivalDate, arrivalTime, policy.timezone);
    if (!arrival) fail(400, "Select a valid arrival time");
    const period = servicePeriod(
      JSON.parse(policy.hours) as ServiceHours[],
      arrivalDate,
      arrivalTime,
      policy.timezone,
    );
    if ((!old || arrival !== old.arrivalAt) && !period.serviceDate)
      fail(400, "Arrival is outside opening hours");
    if (status === "no_show" && arrival > new Date().toISOString())
      fail(400, "Cannot mark a future arrival as a no-show");
    const estimate = data.estimateAt ? new Date(String(data.estimateAt)) : null;
    if (
      estimate &&
      (!Number.isFinite(+estimate) || estimate.toISOString() <= arrival)
    )
      fail(400, "Checkout must follow arrival");
    const estimateAt = estimate?.toISOString() ?? null;
    const release =
      estimateAt ??
      (old &&
      old.arrivalAt === arrival &&
      old.estimateAt === null &&
      old.releaseAt
        ? old.releaseAt
        : period.next);
    const party = bookingParty({
      adults: input.adults, children: input.children,
      pax: input.pax === undefined ? undefined : Number(input.pax),
    }, old ?? undefined);
    if (!party) fail(400, "Invalid party size");
    const table = data.tableId ? field(data.tableId, 120, true) : null;
    const extras = data.extraTables ?? [];
    if (
      !Array.isArray(extras) ||
      extras.length > 100 ||
      extras.some((v) => typeof v !== "string" || v === table) ||
      new Set(extras).size !== extras.length ||
      (!table && extras.length)
    )
      fail(400, "Choose distinct tables and a primary table");
    if (
      old?.status === "checked_in" &&
      (arrival !== old.arrivalAt ||
        table !== old.tableId ||
        JSON.stringify(extras) !== JSON.stringify(old.extraTables))
    )
      fail(409, "Seated party has an active POS table");
    const incoming = data.quote ?? [];
    if (!Array.isArray(incoming) || incoming.length > 100)
      fail(400, "Invalid quote");
    let quote: QuoteLine[] = old?.quote ?? [];
    if (JSON.stringify(incoming) !== JSON.stringify(quote)) {
      const productIds = [...new Set<string>(incoming.flatMap(line =>
        typeof line?.productId === "string" ? [line.productId] : []))];
      const choices = await catalog(env, business, branch, policy, productIds);
      quote = incoming.map((line) => quoteItem(line, choices, old?.quote ?? []));
    }
    const rawPhone = field(data.guestPhone ?? "", 32);
    // Keep historic bookings editable when their original phone would not pass today's validation.
    const phone = old && rawPhone === old.guestPhone ? old.guestPhone : bookingPhone(rawPhone);
    if (phone === null) fail(400, "Enter a valid guest phone number");
    const guestName = field(data.guestName ?? "", 100),
      pref = field(data.preference ?? "", 100),
      detail = field(data.preferenceText ?? "", 500),
      note = field(data.note ?? "", 2000),
      internal = field(data.internalNote ?? "", 2000);
    const id =
      old?.id ??
      "BK-" +
        crypto.randomUUID().replaceAll("-", "").slice(0, 16).toUpperCase();
    const guard = `EXISTS(SELECT 1 FROM businesses b ${bookingPolicyJoins} JOIN branches br ON br.business_id=b.id JOIN branch_booking_settings bs ON bs.branch_id=br.id AND bs.business_id=b.id WHERE b.id=? AND br.id=? AND br.is_active=1 AND bs.enabled=1 AND (${bookingEnabled}))`;
    const values = [
      arrivalDate,
      arrivalTime,
      arrival,
      party.pax,
      guestName,
      phone,
      pref,
      detail,
      note,
      internal,
      status,
      table,
      JSON.stringify(extras),
      JSON.stringify(quote),
      estimateAt,
      release,
      actor,
    ];
    const cols = [
      "arrival_date",
      "arrival_time",
      "arrival_at",
      "pax",
      "guest_name",
      "guest_phone",
      "preference",
      "preference_text",
      "note",
      "internal_note",
      "status",
      "table_id",
      "extra_tables_json",
      "quote_json",
      "estimate_at",
      "release_at",
      "editor",
    ];
    const submissionId = create ? field(input.submissionId, 100, true) : "";
    // A zero-child split has the same meaning and replay key as the original pax-only request.
    const hash = create ? await bookingHash([actor, branch, ...values.map((value, i) =>
      // Catalog display metadata is outside the original idempotency contract.
      cols[i] === "quote_json" ? JSON.stringify(quote.map(({ productCode, unit, ...line }) => line)) : value
    ), ...(party.children ? [party.children] : [])]) : "";
    cols.push("children");
    values.push(party.children);
    const replay = async () => {
      const prior = await db
        .prepare(
          "SELECT id,request_hash AS hash FROM bookings WHERE business_id=? AND source='staff' AND submission_id=?",
        )
        .bind(business, submissionId)
        .first<{ id: string; hash: string }>();
      if (!prior) return null;
      if (prior.hash !== hash)
        fail(409, "Booking submission already used for different details.");
      return reply({ booking: await readHost(db, business, prior.id) });
    };
    const write = create
      ? db
          .prepare(
            `INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,timezone,terms_language,terms_version,terms_text,terms_accepted_at,source,${cols}) SELECT ?,?,?,?,?,?,NULL,'','',NULL,'staff',${cols.map(() => "?")} WHERE ${guard}`,
          )
          .bind(
            id,
            business,
            branch,
            submissionId,
            hash,
            policy.timezone,
            ...values,
            business,
            branch,
          )
      : db
          .prepare(
            `UPDATE bookings SET ${cols.map((c) => c + "=?")},checked_out_at=CASE WHEN ?='checked_out' THEN strftime('%Y-%m-%dT%H:%M:%fZ','now') ELSE checked_out_at END,revision=revision+1,updated_at=CURRENT_TIMESTAMP WHERE id=? AND business_id=? AND revision=? AND (checkin_key IS NULL OR status='checked_in') AND ${guard}`,
          )
          .bind(
            ...values,
            status,
            id,
            business,
            old!.revision,
            business,
            branch,
          );
    if (create) {
      const previous = await replay();
      if (previous) return previous;
    }
    const updated = old
      ? captureWebhook(
          db,
          "bookings",
          "updated",
          "r.id=?1 AND r.business_id=?2 AND r.revision=?3 AND " +
            guard.replace("b.id=? AND br.id=?", "b.id=?4 AND br.id=?5"),
          [id, business, old.revision, business, branch, status],
          "?6",
        )
      : null;
    const batch = updated
      ? [updated, write]
      : [
          write,
          captureWebhook(
            db,
            "bookings",
            "inserted",
            "r.business_id=? AND r.id=?",
            [business, id],
          ),
        ];
    try {
      const result = await db.batch(batch);
      if (!result[updated ? 1 : 0].meta.changes)
        fail(409, "Booking changed. Reload.");
    } catch (e) {
      if (create && String(e).includes("UNIQUE constraint")) {
        const previous = await replay();
        if (previous) return previous;
      }
      if (String(e).includes("BOOKING_TABLE_CONFLICT")) {
        const conflict = await db
          .prepare(
            `SELECT t.label,h.arrival_date AS day,h.arrival_time AS time FROM booking_holds h JOIN restaurant_tables t ON t.id=h.assigned_table WHERE h.business_id=? AND h.id<>? AND h.assigned_table IN (SELECT value FROM json_each(?)) AND h.arrival_at<coalesce(?,'9999') AND ?<coalesce(h.release_at,'9999') LIMIT 1`,
          )
          .bind(
            business,
            id,
            JSON.stringify([table, ...extras]),
            release,
            arrival,
          )
          .first<{ label: string; day: string; time: string }>();
        if (conflict)
          fail(
            409,
            `Table ${conflict.label} is reserved for ${conflict.day} at ${conflict.time}.`,
          );
      }
      throw e;
    }
    scheduleBranchWebhooks(env, execution, business);
    if (create) {
      execution.waitUntil(deliverTelegramNotifications(env, "Booking", id));
      execution.waitUntil(deliverBookingAlert(env, id));
    }
    return reply(
      { booking: await readHost(db, business, id) },
      create ? 201 : 200,
    );
  } catch (e) {
    return problem(e);
  }
}
