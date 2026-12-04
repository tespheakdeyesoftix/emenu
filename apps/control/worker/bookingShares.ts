import type { SharedBooking } from "../../../shared/bookingShares";
import type { Env } from "./index";
import {
  bodyOf,
  choice,
  digest,
  errorResponse,
  missing,
  newId,
  respond,
  sql,
} from "./posApiCore";

export async function manageBookingShares(
  request: Request,
  db: D1Database,
  businessId: string,
  userId: string,
  bookingId: string,
  shareId?: string,
) {
  try {
    const booking = await sql(
      db,
      "SELECT id FROM bookings WHERE business_id=? AND id=?",
      businessId,
      bookingId,
    ).first();
    if (!booking) missing("Booking");
    if (request.method === "GET" && !shareId) {
      const { results } = await sql(
        db,
        `SELECT id,locale,created_at,expires_at FROM booking_shares
        WHERE business_id=? AND booking_id=? AND revoked_at IS NULL AND expires_at>unixepoch()
        ORDER BY created_at DESC,id DESC`,
        businessId,
        bookingId,
      ).all();
      return respond({ shares: results });
    }
    if (request.method === "DELETE" && shareId) {
      const result = await sql(
        db,
        `UPDATE booking_shares SET revoked_at=unixepoch()
        WHERE business_id=? AND booking_id=? AND id=? AND revoked_at IS NULL`,
        businessId,
        bookingId,
        shareId,
      ).run();
      if (!result.meta.changes) missing("Booking link");
      return respond({ ok: true });
    }
    if (request.method !== "POST" || shareId)
      return respond({ error: "Method not allowed" }, 405);

    const input = await bodyOf(request);
    const locale = choice(input.locale ?? "en", "locale", [
      "en",
      "km",
    ] as const);
    const token = Array.from(
      crypto.getRandomValues(new Uint8Array(32)),
      (byte) => byte.toString(16).padStart(2, "0"),
    ).join("");
    const id = newId("bkshare");
    const createdAt = Math.floor(Date.now() / 1000);
    const expiresAt = createdAt + 30 * 86400;
    await sql(
      db,
      `INSERT INTO booking_shares (id,business_id,booking_id,token_hash,locale,created_by,created_at,expires_at)
      VALUES (?,?,?,?,?,?,?,?)`,
      id,
      businessId,
      bookingId,
      await digest(token),
      locale,
      userId,
      createdAt,
      expiresAt,
    ).run();
    return respond(
      { id, token, locale, created_at: createdAt, expires_at: expiresAt },
      201,
    );
  } catch (error) {
    return errorResponse(error);
  }
}

type PublicRow = SharedBooking["booking"] & {
  businessName: string;
  locale: SharedBooking["locale"];
  timezone: string;
};

export async function readSharedBooking(
  request: Request,
  env: Env,
  token: string,
) {
  const headers = {
    "content-type": "application/json; charset=utf-8",
    "cache-control": "private, no-store",
    "referrer-policy": "no-referrer",
    "x-robots-tag": "noindex, nofollow, noarchive",
  };
  if (request.method !== "GET") {
    return Response.json(
      { error: "Method not allowed" },
      { status: 405, headers: { ...headers, allow: "GET" } },
    );
  }
  const row = /^[a-f0-9]{64}$/.test(token)
    ? await sql(
        env.DB,
        `SELECT bk.id,bk.status,br.name AS branchName,bk.arrival_date AS arrivalDate,
        bk.arrival_time AS arrivalTime,bk.estimate_at AS estimateAt,bk.pax,bk.adults,bk.children,
        b.name AS businessName,s.locale,bk.timezone
      FROM booking_shares s JOIN bookings bk ON bk.id=s.booking_id AND bk.business_id=s.business_id
      JOIN businesses b ON b.id=s.business_id AND b.is_active=1
      JOIN branches br ON br.id=bk.branch_id AND br.business_id=b.id
      WHERE s.token_hash=? AND s.revoked_at IS NULL AND s.expires_at>unixepoch()`,
        await digest(token),
      ).first<PublicRow>()
    : null;
  if (!row)
    return Response.json(
      { error: "Booking link is unavailable or expired" },
      { status: 404, headers },
    );
  const { businessName, locale, timezone, ...booking } = row;
  const result: SharedBooking = {
    booking,
    business: { name: businessName },
    locale,
    timezone,
  };
  return Response.json(result, { headers });
}
