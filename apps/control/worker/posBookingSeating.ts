import { bookingDateAt } from "../../../shared/booking";
import type { HostBooking } from "../../../shared/bookingHost";
import { fail, readHost, reply } from "./bookingHost";
import { bookingEnabled, bookingPolicyJoins } from "./bookingSettings";
import { cachedBranchTableOptions } from "./bookingOptions";
import type { Env } from "./index";
import { Command, PosError, sql, type PosContext } from "./posApiCore";

const activeStatuses = "'open','submitted','bill_requested'";
const tableScope = `FROM restaurant_tables t JOIN table_groups g
  ON g.id=t.group_id AND g.business_id=t.business_id AND g.branch_id=t.branch_id
  WHERE t.business_id=? AND t.branch_id=? AND t.is_active=1 AND g.is_active=1
    AND (? IS NULL OR t.group_id IN (SELECT value FROM json_each(?)))`;
const overlap = (id: string, arrival: string, release: string) => `
  SELECT 1 FROM booking_holds h WHERE h.business_id=t.business_id AND h.branch_id=t.branch_id
    AND h.assigned_table=t.id AND h.id<>${id} AND h.arrival_at<COALESCE(${release},'9999')
    AND ${arrival}<COALESCE(h.release_at,'9999')`;
const occupied = `SELECT 1 FROM sales s WHERE s.business_id=t.business_id
  AND s.branch_id=t.branch_id AND s.table_id=t.id AND s.status IN (${activeStatuses})`;

export function bookingSeatingRestriction(
  ctx: PosContext,
  booking: HostBooking,
  readOnly: boolean,
): PosError | null {
  if (readOnly) return new PosError(403, "BOOKING_READ_ONLY", "This register is read-only.");
  if (booking.checkinPending)
    return new PosError(409, "BOOKING_CHECKIN_PENDING", "Check-in is in progress.");
  if (booking.status !== "requested" && booking.status !== "confirmed")
    return new PosError(409, "BOOKING_SEATING_CLOSED", "Tables can only be changed for requested or confirmed bookings.");
  if (ctx.config.table_mode === "disabled")
    return new PosError(409, "BOOKING_TABLE_SERVICE_DISABLED", "Table service is disabled on this register.");
  return null;
}

function checkOccupancy(ctx: PosContext, booking: HostBooking, timezone: string) {
  return booking.arrivalDate <= bookingDateAt(Date.parse(ctx.now), timezone) &&
    (!booking.releaseAt || booking.releaseAt > ctx.now);
}

async function selectedSeatingOptions(ctx: PosContext, booking: HostBooking, timezone: string, selected: string[]) {
  const checksOccupancy = checkOccupancy(ctx, booking, timezone);
  const groups = ctx.config.table_group_ids ? JSON.stringify(ctx.config.table_group_ids) : null;
  const { results: tables } = await sql(ctx.db, `
    SELECT t.id,COALESCE(NULLIF(t.label,''),t.code) AS label,g.name AS area,
      CASE WHEN EXISTS (${overlap("?", "?", "?")}) THEN 'booked'
        WHEN ? AND EXISTS (${occupied}) AND NOT EXISTS (
          SELECT 1 FROM booking_tables a WHERE a.booking_id=? AND a.table_id=t.id
        ) THEN 'occupied' ELSE 'available' END AS state
    ${tableScope} AND t.id IN (SELECT value FROM json_each(?))
  `, booking.id, booking.releaseAt, booking.arrivalAt, Number(checksOccupancy), booking.id,
    ctx.identity.business_id, ctx.profile.branch_id, groups, groups, JSON.stringify(selected))
    .all<{ id: string; label: string; area: string; state: "booked" | "occupied" | "available" }>();
  return { tables, checksOccupancy };
}

export async function readBookingSeating(env: Env, ctx: PosContext, booking: HostBooking, timezone: string,
  readOnly: boolean, token: string | null) {
  const restriction = bookingSeatingRestriction(ctx, booking, readOnly);
  if (restriction) throw restriction;
  const business = ctx.identity.business_id, branch = ctx.profile.branch_id;
  const checksOccupancy = checkOccupancy(ctx, booking, timezone);
  const [directory, holds, occupiedTables] = await Promise.all([
    cachedBranchTableOptions(env, business, branch, token, "register-seating", async () => (await sql(ctx.db,
      `SELECT t.id,COALESCE(NULLIF(t.label,''),t.code) AS label,g.name AS area,t.group_id AS groupId
       FROM restaurant_tables t JOIN table_groups g ON g.id=t.group_id AND g.business_id=t.business_id AND g.branch_id=t.branch_id
       WHERE t.business_id=? AND t.branch_id=? AND t.is_active=1 AND g.is_active=1 ORDER BY g.sort_order,g.name,t.sort_order,t.code`,
      business, branch).all<{ id: string; label: string; area: string; groupId: string }>()).results),
    sql(ctx.db, `SELECT DISTINCT h.assigned_table AS id FROM booking_holds h WHERE h.business_id=? AND h.branch_id=?
      AND h.id<>? AND h.arrival_at<COALESCE(?,'9999') AND ?<COALESCE(h.release_at,'9999')`,
      business, branch, booking.id, booking.releaseAt, booking.arrivalAt).all<{ id: string }>(),
    checksOccupancy ? sql(ctx.db, `SELECT DISTINCT s.table_id AS id FROM sales s WHERE s.business_id=? AND s.branch_id=?
      AND s.table_id IS NOT NULL AND s.status IN (${activeStatuses})
      AND NOT EXISTS (SELECT 1 FROM booking_tables a WHERE a.booking_id=? AND a.table_id=s.table_id)`,
      business, branch, booking.id).all<{ id: string }>() : null,
  ]);
  const booked = new Set(holds.results.map(row => row.id));
  const busy = new Set(occupiedTables?.results.map(row => row.id));
  const groups = ctx.config.table_group_ids && new Set(ctx.config.table_group_ids);
  const tables = directory.filter(table => !groups || groups.has(table.groupId)).map(({ id, label, area }) => ({
    id, label, area, state: booked.has(id) ? "booked" : busy.has(id) ? "occupied" : "available",
  }));
  return reply({ revision: booking.revision, tables, checksOccupancy });
}

export async function saveBookingSeating(
  request: Request,
  ctx: PosContext,
  booking: HostBooking,
  timezone: string,
  readOnly: boolean,
) {
  if (readOnly) throw new PosError(403, "BOOKING_READ_ONLY", "This register is read-only.");
  const command = await Command.read(request, ctx);
  if (command instanceof Response) return command;
  const assertCurrent = (latest: HostBooking) => {
    const restriction = bookingSeatingRestriction(ctx, latest, readOnly);
    if (restriction) throw restriction;
    if (command.body.revision !== latest.revision)
      throw new PosError(409, "BOOKING_CHANGED", "Reload this booking");
  };
  assertCurrent(booking);

  const { tableId, extraTables } = command.body;
  const validId = (id: unknown): id is string =>
    typeof id === "string" && id.length > 0 && id.length <= 120 && id.trim() === id;
  if ((tableId !== null && !validId(tableId)) || !Array.isArray(extraTables) ||
      extraTables.length > 100 || extraTables.some(id => !validId(id) || id === tableId) ||
      extraTables.length !== new Set(extraTables).size || (!tableId && extraTables.length)) {
    fail(400, "Choose distinct tables and a primary table");
  }

  const selected = tableId ? [tableId, ...extraTables] as string[] : [];
  const options = selected.length
    ? await selectedSeatingOptions(ctx, booking, timezone, selected)
    : { tables: [], checksOccupancy: false };
  const selectedLabels = (available: typeof options.tables) => {
    const byId = new Map(available.map(table => [table.id, table]));
    return selected.map(id => {
      const table = byId.get(id);
      if (!table) throw new PosError(409, "BOOKING_TABLE_UNAVAILABLE", "A selected table is no longer available.");
      if (table.state === "booked")
        throw new PosError(409, "BOOKING_TABLE_BOOKED", `Table ${table.label} is already booked.`);
      if (table.state === "occupied")
        throw new PosError(409, "BOOKING_TABLE_OCCUPIED", `Table ${table.label} is occupied in POS.`);
      return table.label;
    });
  };
  const labels = selectedLabels(options.tables);

  const { db, identity, profile } = ctx;
  const groupIds = ctx.config.table_group_ids ? JSON.stringify(ctx.config.table_group_ids) : null;
  // The preview can age while another register is editing. Check availability in the command transaction.
  const guard = {
    // Booking assignments are cloud-owned even when this branch operates a store server.
    allowStoreAuthority: true,
    query: `EXISTS (SELECT 1 FROM bookings bk JOIN businesses b ON b.id=bk.business_id
      ${bookingPolicyJoins}
      JOIN branch_booking_settings bs ON bs.business_id=b.id AND bs.branch_id=bk.branch_id
      WHERE bk.id=? AND bk.business_id=? AND bk.branch_id=? AND bk.revision=?
        AND bk.status IN ('requested','confirmed') AND bk.checkin_key IS NULL
        AND bs.enabled=1 AND (${bookingEnabled})
        AND (SELECT COUNT(*) ${tableScope} AND t.id IN (SELECT value FROM json_each(?))
          AND NOT EXISTS (${overlap("bk.id", "bk.arrival_at", "bk.release_at")})
          AND (NOT ? OR EXISTS (
            SELECT 1 FROM booking_tables a WHERE a.booking_id=bk.id AND a.table_id=t.id
          ) OR NOT EXISTS (${occupied}))) = ?
    )`,
    params: [booking.id, identity.business_id, profile.branch_id, booking.revision,
      identity.business_id, profile.branch_id, groupIds, groupIds, JSON.stringify(selected),
      Number(options.checksOccupancy), selected.length],
  };

  try {
    return await command.commit(200, guard, [
      sql(db, `UPDATE bookings SET table_id=?,extra_tables_json=?,revision=revision+1,editor=?,
        updated_at=CURRENT_TIMESTAMP WHERE id=? AND business_id=? AND branch_id=?`,
        tableId, JSON.stringify(extraTables), "pos:" + identity.user_id,
        booking.id, identity.business_id, profile.branch_id),
    ], {
      query: "SELECT ?",
      params: [JSON.stringify({ booking: { ...booking, tableId, extraTables, tableLabels: labels,
        revision: booking.revision + 1, tableConflict: false, canAssignTables: true,
        seatingRestriction: null, timezone } })],
    });
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    // Explain changes that occurred between the preview and the atomic write.
    if (/POS_STATE_CONFLICT|BOOKING_TABLE_CONFLICT|BOOKING_INVALID_TABLE/.test(String(error))) {
      const latest = await readHost(db, identity.business_id, booking.id, profile.branch_id);
      assertCurrent(latest);
      if (selected.length)
        selectedLabels((await selectedSeatingOptions(ctx, latest, timezone, selected)).tables);
    }
    throw error;
  }
}
