import { storedBookingColors, validColorOverrides } from "../../../shared/bookingAppearance";
import {
  bookingDefaults,
  validBookingDate,
  type BookingBranch,
} from "../../../shared/booking";
import type { Env } from "./index";

export const bookingPolicyJoins = `
  LEFT JOIN business_booking_settings settings ON settings.business_id=b.id
  LEFT JOIN business_subscriptions subscription ON subscription.business_id=b.id
  LEFT JOIN subscription_plans plan ON plan.id=subscription.plan_id`;

const planIncludesBooking = `EXISTS (
  SELECT 1 FROM json_each(CASE WHEN json_valid(plan.features_json) THEN plan.features_json ELSE '[]' END)
  WHERE value='bookings'
)`;

export const bookingEnabled = `b.is_active=1 AND COALESCE(settings.enabled,0)=1
  AND ${planIncludesBooking} AND subscription.status NOT IN ('past_due','canceled')
  AND (subscription.current_period_end_at IS NULL OR julianday(subscription.current_period_end_at)>julianday('now'))`;

export const bookingSettingsColumns = `settings.slot_minutes AS slotMinutes, settings.notice_minutes AS noticeMinutes,
  settings.advance_days AS advanceDays, settings.min_pax AS minPax, settings.max_pax AS maxPax,
  settings.terms_km AS termsKm, settings.terms_en AS termsEn, settings.terms_version AS termsVersion`;

export type BookingRules = typeof bookingDefaults & {
  termsKm: string;
  termsEn: string;
  termsVersion: string;
};

const success = (data: unknown) => ({ ok: true as const, data });
const failure = (status: number, error: string) => ({
  ok: false as const,
  status,
  error,
});

export function parseBookingDates(json: string | null) {
  try {
    const dates: unknown = JSON.parse(json ?? "[]");
    return Array.isArray(dates)
      ? dates.filter(
          (date): date is string =>
            typeof date === "string" && validBookingDate(date),
        )
      : [];
  } catch {
    return [];
  }
}

export async function bookingWorkspaceAccess(
  db: D1Database,
  auth: { businessId: string; role: string; canViewBookings: number; canManageBookings?:number },
) {
  const manager = auth.role === "owner" || auth.role === "manager" || auth.canManageBookings===1;
  if (!manager && auth.canViewBookings !== 1)
    return { visible: false, canManage: false };
  const access = await db
    .prepare(
      `SELECT CASE WHEN (${bookingEnabled}) THEN 'enabled'
    WHEN EXISTS (SELECT 1 FROM bookings WHERE business_id=b.id) THEN 'history' END AS access
    FROM businesses b ${bookingPolicyJoins} WHERE b.id=?`,
    )
    .bind(auth.businessId)
    .first<"enabled" | "history">("access");
  return {
    visible: Boolean(access),
    canManage: manager && access === "enabled",
  };
}

async function readBookingFeature(db: D1Database, businessId: string) {
  const feature = await db
    .prepare(
      `SELECT COALESCE(settings.enabled,0) AS enabled, ${planIncludesBooking} AS planIncluded,
      plan.name AS planName, (${bookingEnabled}) AS effective
      FROM businesses b ${bookingPolicyJoins} WHERE b.id=?`,
    )
    .bind(businessId)
    .first<{
      enabled: number;
      planIncluded: number;
      planName: string | null;
      effective: number | null;
    }>();
  return {
    enabled: Boolean(feature?.enabled),
    planIncluded: Boolean(feature?.planIncluded),
    planName: feature?.planName ?? null,
    effective: Boolean(feature?.effective),
  };
}

async function featureSummary(db: D1Database, businessId: string) {
  const [{ enabled, planIncluded, effective }, staff] = await Promise.all([
    readBookingFeature(db, businessId),
    db
      .prepare(
        `SELECT u.id AS userId,u.display_name AS name,u.email,m.can_manage_bookings AS canManage,m.can_view_bookings AS canView
      FROM memberships m JOIN users u ON u.id=m.user_id WHERE m.business_id=? AND m.role NOT IN ('owner','manager')
      ORDER BY u.display_name,u.id`,
      )
      .bind(businessId)
      .all<{ userId: string; name: string; email: string; canManage:number; canView: number }>(),
  ]);
  return {
    enabled,
    planIncluded,
    effective,
    staff: staff.results.map((member) => ({
      ...member,
      canView: Boolean(member.canView),
      canManage:Boolean(member.canManage),
    })),
  };
}

type SettingsBranch = BookingBranch & {
  active: number;
  enabled: number;
  blockedDatesJson: string;
};

async function settingsSummary(db: D1Database, businessId: string) {
  const [rules, branches, feature] = await Promise.all([
    db
      .prepare(
        `SELECT ${bookingSettingsColumns},settings.revision
      FROM business_booking_settings settings WHERE business_id=?`,
      )
      .bind(businessId)
      .first<BookingRules>(),
    db
      .prepare(
        `SELECT br.id,br.slug,br.name,br.is_active AS active,COALESCE(bs.enabled,0) AS enabled,
      COALESCE(bs.blocked_dates_json,'[]') AS blockedDatesJson
      FROM branches br LEFT JOIN branch_booking_settings bs ON bs.business_id=br.business_id AND bs.branch_id=br.id
      WHERE br.business_id=? ORDER BY br.is_default DESC,br.name,br.id`,
      )
      .bind(businessId)
      .all<SettingsBranch>(),
    readBookingFeature(db, businessId),
  ]);
  return {
    ...bookingDefaults,
    termsKm: "",
    termsEn: "",
    termsVersion: "",
    revision: 0,
    ...rules,
    publication: {
      ...feature,
      termsPublished: Boolean(rules?.termsVersion),
    },
    branches: branches.results.map(
      ({ active, enabled, blockedDatesJson, ...branch }) => ({
        ...branch,
        active: Boolean(active),
        enabled: Boolean(enabled),
        blockedDates: parseBookingDates(blockedDatesJson),
      }),
    ),
  };
}

function validInteger(
  value: unknown,
  min: number,
  max: number,
): value is number {
  return (
    typeof value === "number" &&
    Number.isInteger(value) &&
    value >= min &&
    value <= max
  );
}

export async function bookingHash(value: unknown) {
  const buffer = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(JSON.stringify(value)),
  );
  return [...new Uint8Array(buffer)]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

export async function manageBookingSettings(
  env: Env,
  businessId: string,
  action: "feature" | "settings",
  method: "GET" | "PUT",
  input: Record<string, unknown>,
  audit: ((event: string) => D1PreparedStatement) | null,
  control = false,
) {
  const db = env.DB;
  const business = await db
    .prepare("SELECT 1 FROM businesses WHERE id=?")
    .bind(businessId)
    .first();
  if (!business) return failure(404, "Business not found");
  if (action === "feature") {
    if (method === "GET") return success(await featureSummary(db, businessId));
    if (typeof input.enabled === "boolean" && Object.keys(input).length === 1) {
      await db.batch([
        db
          .prepare(
            `INSERT INTO business_booking_settings (business_id,enabled,min_pax,max_pax) VALUES (?,?,?,?)
          ON CONFLICT(business_id) DO UPDATE SET enabled=excluded.enabled,revision=revision+1`,
          )
          .bind(
            businessId,
            Number(input.enabled),
            bookingDefaults.minPax,
            bookingDefaults.maxPax,
          ),
        audit!("booking.feature_updated"),
      ]);
    } else if (
      typeof input.userId === "string" &&
      (typeof input.canView === "boolean" || typeof input.canManage === "boolean") &&
      Object.keys(input).length === 2
    ) {
      const membership = await db
        .prepare(
          `SELECT role FROM memberships WHERE business_id=? AND user_id=?
        AND role NOT IN ('owner','manager')`,
        )
        .bind(businessId, input.userId)
        .first();
      if (!membership) return failure(404, "Staff membership not found");
      await db.batch([
        db
          .prepare(
            `UPDATE memberships SET can_view_bookings=COALESCE(?,can_view_bookings),can_manage_bookings=COALESCE(?,can_manage_bookings) WHERE business_id=? AND user_id=?
          AND role NOT IN ('owner','manager')`,
          )
          .bind(input.canManage===true?1:typeof input.canView==="boolean"?Number(input.canView):null,input.canView===false?0:typeof input.canManage==="boolean"?Number(input.canManage):null, businessId, input.userId),
        audit!("booking.staff_access_updated"),
      ]);
    } else
      return failure(
        400,
        "Provide the business switch or a staff Booking grant",
      );
    return success(await featureSummary(db, businessId));
  }

  if (method === "GET") return success(await settingsSummary(db, businessId));
  const { slotMinutes, noticeMinutes, advanceDays, minPax, maxPax } = input;
  if (
    !validInteger(slotMinutes, 5, 240) ||
    !validInteger(noticeMinutes, 0, 525600) ||
    !validInteger(advanceDays, 0, 365) ||
    !validInteger(minPax, 1, 1000) ||
    !validInteger(maxPax, minPax, 1000)
  )
    return failure(
      400,
      "Enter valid slot, booking window, and party size limits",
    );
  if (
    typeof input.termsKm !== "string" ||
    typeof input.termsEn !== "string" ||
    input.termsKm.length > 10000 ||
    input.termsEn.length > 10000 ||
    !Array.isArray(input.branches)
  )
    return failure(400, "Enter valid booking terms and branch settings");
  const termsKm = input.termsKm.trim(),
    termsEn = input.termsEn.trim();
  const termsVersion =
    termsKm && termsEn ? await bookingHash([termsKm, termsEn]) : "";
  const branches = await db
    .prepare("SELECT id FROM branches WHERE business_id=?")
    .bind(businessId)
    .all<{ id: string }>();
  const allowed = new Set(branches.results.map((branch) => branch.id));
  if (control && (!validInteger(input.revision, 0, Number.MAX_SAFE_INTEGER) || !validColorOverrides(input.statusColors)))
    return failure(400, "Invalid booking settings revision or status colors");
  const guard = control ? " WHERE EXISTS (SELECT 1 FROM business_booking_settings WHERE business_id=? AND revision=?)" : "";
  const guardArgs = control ? [businessId, Number(input.revision)] : [];
  const updates: D1PreparedStatement[] = [];
  for (const branch of input.branches) {
    if (
      !branch ||
      typeof branch !== "object" ||
      typeof branch.id !== "string" ||
      !allowed.delete(branch.id) ||
      (control ? branch.enabled !== undefined : typeof branch.enabled !== "boolean") ||
      !Array.isArray(branch.blockedDates) ||
      branch.blockedDates.length > 366 ||
      !branch.blockedDates.every(
        (date: unknown) => typeof date === "string" && validBookingDate(date),
      )
    )
      return failure(
        400,
        "Enter valid, distinct branches and blocked dates for this business",
      );
    updates.push(
      db
        .prepare(
          `INSERT INTO branch_booking_settings (business_id,branch_id,enabled,blocked_dates_json)
      SELECT ?,?,?,? ${guard || "WHERE 1"} ON CONFLICT(business_id,branch_id) DO UPDATE SET ${control ? "" : "enabled=excluded.enabled,"}
      blocked_dates_json=excluded.blocked_dates_json`,
        )
        .bind(
          businessId,
          branch.id,
          Number(branch.enabled === true),
          JSON.stringify([...new Set(branch.blockedDates)].sort()),
          ...guardArgs,
        ),
    );
  }
  if (control)
    updates.push(db.prepare(`UPDATE businesses SET booking_settings_json=json_set(booking_settings_json,'$.statusColors',json(?))
      WHERE id=? AND EXISTS (SELECT 1 FROM business_booking_settings WHERE business_id=? AND revision=?)`)
      .bind(JSON.stringify(input.statusColors), businessId, ...guardArgs));
  const results = await db.batch([
    ...updates,
    db
      .prepare(
        `INSERT INTO business_booking_settings
      (business_id,slot_minutes,notice_minutes,advance_days,min_pax,max_pax,terms_km,terms_en,terms_version)
      SELECT ?,?,?,?,?,?,?,?,? ${guard || "WHERE 1"}
      ON CONFLICT(business_id) DO UPDATE SET slot_minutes=excluded.slot_minutes,notice_minutes=excluded.notice_minutes,
      advance_days=excluded.advance_days,min_pax=excluded.min_pax,max_pax=excluded.max_pax,
      terms_km=excluded.terms_km,terms_en=excluded.terms_en,terms_version=excluded.terms_version,revision=revision+1`,
      )
      .bind(
        businessId,
        slotMinutes,
        noticeMinutes,
        advanceDays,
        minPax,
        maxPax,
        termsKm,
        termsEn,
        termsVersion,
        ...guardArgs,
      ),
    ...(audit ? [audit("booking.settings_updated")] : []),
  ]);
  if (control && !results[updates.length].meta.changes)
    return failure(409, "Booking settings changed. Reload before saving.");
  return success(control ? null : await settingsSummary(db, businessId));
}

export async function controlBookingSettings(request: Request, env: Env, businessId: string, canEdit: boolean) {
  if (request.method === "PUT") {
    if (!canEdit) return Response.json({ error: "Booking settings are read-only" }, { status: 403 });
    const input = await request.json<Record<string, unknown>>().catch(() => null);
    if (!input || typeof input !== "object" || Array.isArray(input)) return Response.json({error:"Invalid booking settings"}, {status:400});
    const saved = await manageBookingSettings(env, businessId, "settings", "PUT", input, null, true);
    if (!saved.ok) return Response.json({ error: saved.error }, {status: saved.status});
  } else if (request.method !== "GET") return new Response(null, {status:405});
  const [settings, business, notifications] = await Promise.all([
    settingsSummary(env.DB, businessId),
    env.DB.prepare("SELECT booking_settings_json AS preferences,business_hours_json AS hours,timezone FROM businesses WHERE id=?")
      .bind(businessId).first<{preferences:string;hours:string;timezone:string}>(),
    env.DB.prepare(`SELECT br.id,
      (EXISTS(SELECT 1 FROM telegram_notifications n WHERE n.business_id=br.business_id AND n.source='Booking' AND n.enabled=1 AND (n.branch_id IS NULL OR n.branch_id=br.id))
       OR EXISTS(SELECT 1 FROM business_booking_settings s JOIN branch_booking_settings bs ON bs.business_id=s.business_id WHERE s.business_id=br.business_id AND bs.branch_id=br.id AND s.telegram_enabled=1 AND s.encrypted_token IS NOT NULL AND trim(bs.chat_id)!='')) AS telegram
      FROM branches br WHERE br.business_id=?`).bind(businessId).all<{id:string;telegram:number}>(),
  ]);
  const enabled = new Set(notifications.results.filter(b=>b.telegram).map(b=>b.id));
  return Response.json({ ...settings, canEdit, statusColors: storedBookingColors(business?.preferences ?? null),
    hours: JSON.parse(business?.hours || "[]"), timezone: business?.timezone,
    branches: settings.branches.map(b=>({...b,telegram:enabled.has(b.id)})),
  }, {headers:{"Cache-Control":"no-store"}});
}
