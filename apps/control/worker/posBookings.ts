import {
  bookingDateAt,
  addBookingDays,
  validBookingDate,
} from "../../../shared/booking";
import type { Env } from "./index";
import {
  Command,
  sql,
  type PosDependencies,
  type PosContext,
} from "./posApiCore";
import { getCatalog } from "./posApiCatalog";
import { bookingEnabled, bookingPolicyJoins } from "./bookingSettings";
import { readHost, branchPolicy, reply, fail, problem } from "./bookingHost";
import { servicePeriod, localInstant } from "./bookingServiceTime";
import { bookingSeatingRestriction, readBookingSeating, saveBookingSeating } from "./posBookingSeating";
import { posBookingCheckIn } from "./posBookingCheckIn";
import { captureWebhook } from "./webhookEvents";
import { scheduleBranchWebhooks } from "./webhookDelivery";

const assignedTables = `FROM booking_tables a JOIN restaurant_tables t ON t.id=a.table_id
  WHERE a.booking_id=? AND t.business_id=? AND t.branch_id=? ORDER BY a.is_primary DESC,t.sort_order,t.id`;

async function arrivalBookings(ctx: PosContext, url: URL, zone: string) {
  const now = Date.parse(ctx.now);
  const today = bookingDateAt(now, zone);
  const midnight = localInstant(addBookingDays(today, 1), "00:00", zone);
  const rolloverSeconds = midnight ? Math.max(1, Math.ceil((Date.parse(midnight) - now) / 1000)) : 3600;
  const { db, identity, profile } = ctx;
  if (url.searchParams.get("count_only") === "1") {
    const count = await db.prepare(`SELECT COUNT(*) AS count FROM bookings
      WHERE business_id=? AND branch_id=? AND arrival_date=? AND status IN ('requested','confirmed')`)
      .bind(identity.business_id, profile.branch_id, today).first<number>("count");
    return reply({ arrivalCount: count ?? 0 });
  }
  const page = Number(url.searchParams.get("page") || 1);
  const search = (url.searchParams.get("q") ?? "").trim();
  if (!Number.isSafeInteger(page) || page < 1 || page > 100000 || search.length > 200)
    fail(400, "Invalid booking search or page");
  const todayOnly = url.searchParams.get("today_only") === "1";
  const args: (string | number)[] = [identity.business_id, profile.branch_id, today];
  const scope = todayOnly
    ? "b.arrival_date=? AND b.status IN ('requested','confirmed')"
    : "b.arrival_date>=? AND (b.status IN ('requested','confirmed') OR (b.status='checked_in' AND b.arrival_date=?))";
  if (!todayOnly) args.push(today);
  let filter = "";
  if (search) {
    filter = " AND (instr(lower(b.guest_name),lower(?))>0 OR instr(b.guest_phone,?)>0 OR instr(lower(b.id),lower(?))>0)";
    args.push(search, search, search);
  }
  const { results } = await db.prepare(
    `SELECT b.id,b.status,b.arrival_date AS arrivalDate,b.arrival_time AS arrivalTime,
      b.guest_name AS guestName,b.guest_phone AS guestPhone,b.pax,
      (SELECT json_group_array(label) FROM (SELECT coalesce(nullif(t.label,''),t.code) AS label
        FROM booking_tables a JOIN restaurant_tables t ON t.id=a.table_id
        WHERE a.booking_id=b.id AND t.business_id=b.business_id AND t.branch_id=b.branch_id
        ORDER BY a.is_primary DESC,t.sort_order,t.id)) AS tableLabels
      FROM bookings b WHERE b.business_id=? AND b.branch_id=? AND ${scope}` +
      filter + " ORDER BY b.arrival_date,b.arrival_time,b.id LIMIT 51 OFFSET ?",
  ).bind(...args, (page - 1) * 50).all();
  return reply({ today, rolloverSeconds, page, hasMore: results.length > 50,
    bookings: results.slice(0, 50).map(row => ({ ...row, tableLabels: JSON.parse(String(row.tableLabels)) })),
  });
}

export async function posBookings(
  request: Request,
  env: Env,
  deps: PosDependencies,
  ctx: PosContext,
  path: string,
  readOnly: boolean,
  execution: ExecutionContext | undefined,
) {
  try {
    const { db, identity, profile } = ctx,
      business = identity.business_id,
      branch = profile.branch_id,
      actor = identity.user_id;
    const policy = await branchPolicy(db, business, branch);
    if (!policy.enabled) fail(403, "Bookings unavailable for this branch");
    const url = new URL(request.url);
    if (path === "/bookings/arrivals") {
      if (request.method !== "GET") fail(405, "Method not allowed");
      return await arrivalBookings(ctx, url, policy.timezone);
    }
    const match =
        /^\/bookings(?:\/(BK-[A-F0-9]{16})(?:\/(check-in|start-check-in|complete-check-in|abandon-check-in|checkout|table-availability|seating))?)?$/.exec(
          path,
        );
    if (!match) fail(404, "Booking endpoint not found");
    const [, id, action] = match;
    if (request.method === "GET" && !id) {
      const now = new Date(ctx.now),
        zone = policy.timezone;
      const today = bookingDateAt(+now, zone);
      const time = new Intl.DateTimeFormat("en-GB", {
        timeZone: zone,
        hour: "2-digit",
        minute: "2-digit",
        hourCycle: "h23",
      }).format(now);
      const hours = JSON.parse(policy.hours),
        supplied = url.searchParams.get("date");
      const date =
        supplied ??
        servicePeriod(hours, today, time, zone).lastOpeningDate ??
        today;
      if (!validBookingDate(date)) fail(400, "Invalid service date");
      const day = hours.find(
        (h: { day: number; enabled: boolean }) =>
          h.enabled && h.day === new Date(date + "T00:00Z").getUTCDay(),
      );
      const start = localInstant(date, day?.open ?? "00:00", zone);
      const end =
        servicePeriod(hours, date, day?.open ?? "00:00", zone).next ??
        localInstant(addBookingDays(date, 1), "00:00", zone);
      const page = Number(url.searchParams.get("page") || 1);
      if (!Number.isSafeInteger(page) || page < 1 || page > 100000)
        fail(400, "Invalid page");
      const { results } = await db
        .prepare(
          `SELECT id,status,arrival_date,arrival_time,guest_name,pax,table_id,extra_tables_json,revision FROM bookings WHERE business_id=? AND branch_id=? AND (status='checked_in' OR (status IN ('requested','confirmed') AND arrival_at>=? AND arrival_at<?)) ORDER BY arrival_at,id LIMIT 101 OFFSET ?`,
        )
        .bind(business, branch, start, end, (page - 1) * 100)
        .all();
      return reply({
        date,
        page,
        hasMore: results.length > 100,
        bookings: results.slice(0, 100).map(({ extra_tables_json, ...b }) => ({
          ...b,
          extra_table_ids: JSON.parse(String(extra_tables_json)),
        })),
      });
    }
    if (!id) fail(405, "Method not allowed");
    const booking = await readHost(db, business, id, branch);
    if (action === "check-in") return await posBookingCheckIn(request, env, deps, ctx, booking, readOnly, execution);
    if (action === "table-availability" && request.method === "GET")
      return await readBookingSeating(env, ctx, booking, policy.timezone, readOnly, policy.table_options_token);
    if (action === "seating" && request.method === "POST")
      return await saveBookingSeating(request, ctx, booking, policy.timezone, readOnly);
    if (action === "seating" || action === "table-availability") fail(405, "Method not allowed");
    const device = await sql(
      db,
      "SELECT COALESCE(device_credential_id,token_hash) AS device FROM pos_sessions WHERE token_hash=?",
      identity.token_hash,
    ).first<string>("device");
    const operation = await sql(
      db,
      "SELECT checkin_key AS key,checkin_profile AS profile,checkin_operator AS actor,checkin_device AS device FROM bookings WHERE id=?",
      id,
    ).first<{
      key: string | null;
      profile: string | null;
      actor: string | null;
      device: string | null;
    }>();
    const own =
      operation?.profile === profile.id &&
      operation?.actor === actor &&
      operation?.device === device;
    if (request.method === "GET" && !action) {
      const seatingRestriction = bookingSeatingRestriction(ctx, booking, readOnly);
      return reply({
        booking: {
          ...booking,
          timezone: policy.timezone,
          canAssignTables: seatingRestriction === null,
          canCheckIn: !readOnly && booking.status === "confirmed" && !booking.checkinPending,
          seatingRestriction: seatingRestriction?.code ?? null,
          tableLabels: (await sql(db, "SELECT coalesce(nullif(t.label,''),t.code) AS label " + assignedTables,
            id, business, branch).all<{ label: string }>()).results.map(t => t.label),
        },
        operation:
          own && operation?.key
            ? {
                id: operation.key,
                saleCommandKey: "booking_sale_" + operation.key,
              }
            : null,
      });
    }
    if (!action || request.method !== "POST") fail(405, "Method not allowed");
    if (readOnly) fail(403, "POS is read-only");
    const command = await Command.read(request, ctx);
    if (command instanceof Response) return command;
    const revision = command.body.revision;
    if (revision !== booking.revision) fail(409, "Reload this booking");
    let condition = "",
      args: unknown[] = [],
      updates = "",
      values: unknown[] = [],
      result: Record<string, unknown> = { id, revision: booking.revision + 1 };
    const free = `NOT EXISTS(SELECT 1 FROM booking_tables a JOIN booking_holds h ON h.assigned_table=a.table_id
 WHERE a.booking_id=bk.id AND h.id<>bk.id AND (h.checkin_key IS NOT NULL AND h.status='confirmed' OR h.status='checked_in' AND (h.estimate_at IS NOT NULL OR coalesce(h.release_at,'9999')>?)))`;
    if (action === "start-check-in") {
      if (booking.status !== "confirmed" || !booking.tableId || operation?.key)
        fail(
          409,
          "Confirm and assign the booking, or resume its existing check-in",
        );
      if (ctx.config.table_mode === "disabled")
        fail(409, "Select a register with table service");
      const items = [];
      type RegisterProduct = {
        price_minor: number;
        portions: { id: string; price_minor: number }[];
        modifier_groups: { id: string; required: boolean; multiple: boolean; options: { id: string; price_minor: number }[] }[];
      };
      const prices = new Map<string, RegisterProduct>();
      for (const line of booking.quote) {
        if (!prices.has(line.productId)) {
          const target = new URL(request.url);
          target.search = new URLSearchParams({
            product_id: line.productId,
          }).toString();
          const data = await (
            await getCatalog(env, deps, ctx, target)
          ).json<{
            products: RegisterProduct[];
          }>();
          if (!data.products[0])
            fail(409, "Product unavailable: " + line.productName);
          prices.set(line.productId, data.products[0]);
        }
        const entry = prices.get(line.productId)!;
        const price = line.portionId
          ? entry.portions.find((p) => p.id === line.portionId)?.price_minor
          : entry.price_minor;
        if (price === undefined)
          fail(409, "Portion unavailable: " + line.portionName);
        const selected = line.modifiers || [];
        const currentOptions = entry.modifier_groups.flatMap(group => {
          const options = group.options.filter(option => selected.some(m => m.groupId === group.id && m.id === option.id));
          if ((group.required && !options.length) || (!group.multiple && options.length > 1))
            fail(409, "Review modifiers for " + line.productName);
          return options;
        });
        if (currentOptions.length !== selected.length) fail(409, "Modifier unavailable: " + line.productName);
        const currentPrice = price + currentOptions.reduce((sum, option) => sum + option.price_minor, 0);
        items.push({
          ...line,
          currentUnitPrice: currentPrice,
          currentCurrency: identity.currency,
          priceChanged:
            currentPrice !== line.unitPrice || identity.currency !== line.currency,
        });
      }
      const key = crypto.randomUUID();
      condition = `bk.status='confirmed' AND bk.table_id IS NOT NULL AND bk.checkin_key IS NULL AND ${free} AND NOT EXISTS(
    SELECT 1 FROM booking_tables a JOIN sales s ON s.table_id=a.table_id WHERE a.booking_id=bk.id AND s.status IN ('open','submitted','bill_requested'))`;
      args = [ctx.now];
      if (ctx.config.table_group_ids) {
        condition +=
          " AND NOT EXISTS(SELECT 1 FROM booking_tables a JOIN restaurant_tables t ON t.id=a.table_id WHERE a.booking_id=bk.id AND t.group_id NOT IN (SELECT value FROM json_each(?)))";
        args.push(JSON.stringify(ctx.config.table_group_ids));
      }
      updates =
        "checkin_key=?,checkin_profile=?,checkin_operator=?,checkin_device=?";
      values = [key, profile.id, actor, device];
      result = {
        ...result,
        booking,
        operationId: key,
        saleCommandKey: "booking_sale_" + key,
        items,
      };
    } else if (action === "checkout") {
      condition = "bk.status='checked_in'";
      updates = "status='checked_out',checked_out_at=?";
      values = [ctx.now];
      result.status = "checked_out";
    } else {
      if (!own || !operation?.key || command.body.operationId !== operation.key)
        fail(409, "Resume this check-in on its originating register");
      condition = "bk.status='confirmed' AND bk.checkin_key=?";
      args = [operation.key];
      const saleCommand = `SELECT json_extract(pc.response_json,'$.id') FROM pos_commands pc WHERE pc.business_id=bk.business_id AND pc.profile_id=? AND pc.actor_id=? AND pc.idempotency_key=?`;
      const commandArgs = [profile.id, actor, "booking_sale_" + operation.key];
      if (action === "abandon-check-in") {
        condition += " AND NOT EXISTS(" + saleCommand + ")";
        args.push(...commandArgs);
        updates =
          "checkin_key=NULL,checkin_profile=NULL,checkin_operator=NULL,checkin_device=NULL";
      } else {
        const sale = command.body.saleId;
        if (typeof sale !== "string" || !sale) fail(400, "Sale ID required");
        condition += ` AND ${free} AND ?=(${saleCommand}) AND EXISTS(SELECT 1 FROM sales s WHERE s.id=? AND s.business_id=bk.business_id AND s.branch_id=bk.branch_id AND s.profile_id=? AND s.table_id=bk.table_id AND s.status IN ('open','submitted','bill_requested')) AND NOT EXISTS(SELECT 1 FROM booking_tables a JOIN sales s ON s.table_id=a.table_id WHERE a.booking_id=bk.id AND s.id<>? AND s.status IN ('open','submitted','bill_requested'))`;
        args.push(ctx.now, sale, ...commandArgs, sale, profile.id, sale);
        updates = "status='checked_in',checked_in_at=?,sale_id=?";
        values = [ctx.now, sale];
        result.status = "checked_in";
      }
    }
    const guard = {
      query: `EXISTS(SELECT 1 FROM bookings bk JOIN businesses b ON b.id=bk.business_id ${bookingPolicyJoins} JOIN branch_booking_settings bs ON bs.business_id=b.id AND bs.branch_id=bk.branch_id WHERE bk.id=? AND bk.business_id=? AND bk.branch_id=? AND bk.revision=? AND bs.enabled=1 AND (${bookingEnabled}) AND ${condition})`,
      params: [id, business, branch, revision, ...args],
    };
    const writes = [
      sql(
        db,
        `UPDATE bookings SET ${updates},revision=revision+1,editor=?,updated_at=CURRENT_TIMESTAMP WHERE id=?`,
        ...values,
        "pos:" + actor,
        id,
      ),
    ];
    if (result.status)
      writes.unshift(
        captureWebhook(
          db,
          "bookings",
          "updated",
          "r.id=?1 AND r.business_id=?2",
          [id, business, result.status],
          "?3",
        ),
      );
    const response = await command.commit(200, guard, writes, {
      query: "SELECT ?",
      params: [JSON.stringify(result)],
    });
    if (result.status && execution)
      scheduleBranchWebhooks(env, execution, business);
    return response;
  } catch (e) {
    return problem(e);
  }
}
