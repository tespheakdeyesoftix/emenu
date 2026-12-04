import type { Env } from "./index";
import { adminBookings } from "./bookings";
import { bookingEnabled, bookingPolicyJoins } from "./bookingSettings";
import {
  activeDeviceSession,
  bodyOf,
  digest,
  errorResponse,
  PosError,
  respond,
  sql,
  type PosContext,
} from "./posApiCore";
import { readSellingOverview } from "./posApiSales";
import { cachedReportResponse } from "./saleReportCache";

// Every child access joins the live parent. Neither a cookie nor a launch code
// can carry a caller-selected tenant, branch, profile, role, or entitlement.
const joins = `FROM pos_sessions s
 JOIN users u ON u.id=s.user_id AND u.password_salt=s.credential_version
 JOIN memberships m ON m.user_id=s.user_id AND m.business_id=s.business_id
 JOIN businesses b ON b.id=s.business_id AND b.is_active=1
 JOIN pos_profiles p ON p.id=s.profile_id AND p.business_id=s.business_id AND p.is_active=1
 JOIN branches br ON br.id=p.branch_id AND br.business_id=b.id AND br.is_active=1
 JOIN branch_mini_apps g ON g.business_id=b.id AND g.branch_id=br.id
 JOIN mini_apps a ON a.id=g.app_id
 ${bookingPolicyJoins}`;
const allowed = `s.expires_at>unixepoch() AND ${activeDeviceSession}
 AND a.enabled=1 AND g.enabled=1 AND COALESCE(plan.pos_enabled,0)=1
 AND subscription.status IN ('active','trialing')
 AND (subscription.current_period_end_at IS NULL OR julianday(subscription.current_period_end_at)>julianday('now'))
 AND (m.role IN ('owner','manager') OR EXISTS(SELECT 1 FROM pos_profile_grants pg
   WHERE pg.business_id=b.id AND pg.profile_id=p.id AND pg.user_id=u.id))
 AND ((a.adapter='dashboard' AND m.role IN ('owner','manager')) OR
   (a.adapter='bookings' AND (m.role IN ('owner','manager') OR m.can_view_bookings=1)
    AND (${bookingEnabled}) AND EXISTS(SELECT 1 FROM branch_booking_settings bs
      WHERE bs.business_id=b.id AND bs.branch_id=br.id AND bs.enabled=1)))`;
const childFrom = (table: string) => `${joins}
 JOIN ${table} c ON c.parent_token_hash=s.token_hash AND c.business_id=b.id
   AND c.branch_id=br.id AND c.app_id=a.id AND c.app_revision=a.revision AND c.grant_revision=g.revision`;
const childWhere = `${allowed} AND c.expires_at>unixepoch()`;
const local = (url: URL) =>
  ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
export function miniAppUrl(value: unknown, allowLocal: boolean) {
  if (typeof value !== "string" || value.length > 2000)
    throw new PosError(400, "INVALID_URL", "Enter a valid mini-app URL");
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    throw new PosError(400, "INVALID_URL", "Enter a valid mini-app URL");
  }
  if (
    url.username ||
    url.password ||
    url.hash ||
    url.search ||
    !(
      url.protocol === "https:" ||
      (allowLocal && local(url) && url.protocol === "http:")
    ) ||
    (!allowLocal && local(url))
  )
    throw new PosError(
      400,
      "INVALID_URL",
      "Use a separate HTTPS origin for each hosted mini app. Local development also allows loopback HTTP.",
    );
  return url;
}
function originCheck(request: Request, origin: string, required = false) {
  const supplied = request.headers.get("origin");
  if ((required && !supplied) || (supplied && supplied !== origin))
    throw new PosError(
      403,
      "MINI_APP_ORIGIN",
      "This request is from a different mini-app origin.",
    );
  if (
    new URL(origin).protocol === "http:" &&
    (!local(new URL(origin)) || !local(new URL(request.url)))
  )
    throw new PosError(
      403,
      "MINI_APP_ORIGIN",
      "HTTP mini apps are available only on local development servers.",
    );
}
function trustedOrigin(origin: string, allowLocal: boolean, configured = "") {
  return (
    allowLocal ||
    configured
      .split(",")
      .map((v) => v.trim())
      .filter(Boolean)
      .includes(origin)
  );
}
const secret = () =>
  [...crypto.getRandomValues(new Uint8Array(32))]
    .map((n) => n.toString(16).padStart(2, "0"))
    .join("");
function cookieName(app: string, origin: string) {
  return (origin.startsWith("https:") ? "__Host-" : "") + "emenu_mini_" + app;
}
const cookieHeader = (
  app: string,
  origin: string,
  token: string,
  age: number,
) =>
  `${cookieName(app, origin)}=${token}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${age}${origin.startsWith("https:") ? "; Secure" : ""}`;
const audit = (
  db: D1Database,
  actor: string,
  action: string,
  business: string | null,
  details: unknown,
) =>
  sql(
    db,
    "INSERT INTO super_admin_audit_log(id,actor_email,action,business_id,details_json) VALUES(?,?,?,?,?)",
    crypto.randomUUID(),
    actor,
    action,
    business,
    JSON.stringify(details),
  );
export async function manageMiniApps(
  db: D1Database,
  actor: string,
  method: string,
  id: string | null,
  business: string | null,
  branch: string | null,
  input: Record<string, unknown>,
  allowLocal = false,
  approvedOrigins = "",
) {
  try {
    if (business && branch) {
      if (
        !(await sql(
          db,
          "SELECT 1 FROM branches WHERE business_id=? AND id=?",
          business,
          branch,
        ).first())
      )
        throw new PosError(404, "NOT_FOUND", "Branch not found");
      if (method === "GET")
        return {
          ok: true as const,
          data: {
            apps: (
              await sql(
                db,
                `SELECT a.*,
        COALESCE(g.enabled,0) AS branch_enabled FROM mini_apps a LEFT JOIN branch_mini_apps g
        ON g.app_id=a.id AND g.business_id=? AND g.branch_id=? ORDER BY a.display_order,a.name`,
                business,
                branch,
              ).all()
            ).results,
          },
        };
      if (method !== "PUT" || !id || typeof input.enabled !== "boolean")
        throw new PosError(
          400,
          "INVALID_REQUEST",
          "Choose a mini app and enabled setting",
        );
      if (!(await sql(db, "SELECT 1 FROM mini_apps WHERE id=?", id).first()))
        throw new PosError(404, "NOT_FOUND", "Mini app not found");
      await db.batch([
        sql(
          db,
          `INSERT INTO branch_mini_apps(business_id,branch_id,app_id,enabled) VALUES(?,?,?,?)
          ON CONFLICT(business_id,branch_id,app_id) DO UPDATE SET enabled=excluded.enabled,revision=revision+1`,
          business,
          branch,
          id,
          Number(input.enabled),
        ),
        audit(db, actor, "mini_app.branch_updated", business, {
          branchId: branch,
          appId: id,
          enabled: input.enabled,
        }),
      ]);
      return { ok: true as const, data: { saved: true } };
    }
    if (method === "GET")
      return {
        ok: true as const,
        data: {
          apps: (
            await sql(
              db,
              `SELECT a.*,
      (SELECT COUNT(*) FROM branch_mini_apps g WHERE g.app_id=a.id AND g.enabled=1) AS enabled_branches
      FROM mini_apps a ORDER BY a.display_order,a.name`,
            ).all()
          ).results,
        },
      };
    const { name, description, adapter, entryUrl, enabled, displayOrder } =
      input;
    const key = id ?? input.id;
    if (
      typeof key !== "string" ||
      !/^[a-z][a-z0-9-]{1,49}$/.test(key) ||
      typeof name !== "string" ||
      !name.trim() ||
      name.length > 80 ||
      typeof description !== "string" ||
      description.length > 500 ||
      !["bookings", "dashboard"].includes(String(adapter)) ||
      typeof enabled !== "boolean" ||
      !Number.isSafeInteger(displayOrder) ||
      Number(displayOrder) < 0
    )
      throw new PosError(
        400,
        "INVALID_REQUEST",
        "Enter valid mini-app details",
      );
    const url = miniAppUrl(entryUrl, allowLocal);
    if (!trustedOrigin(url.origin, allowLocal, approvedOrigins))
      throw new PosError(
        400,
        "MINI_APP_ORIGIN",
        "Configure this hosted origin in MINI_APP_ALLOWED_ORIGINS before enabling it in production.",
      );
    if (!["POST", "PUT"].includes(method))
      throw new PosError(405, "METHOD_NOT_ALLOWED", "Method not allowed");
    const statement = id
      ? sql(
          db,
          `UPDATE mini_apps SET name=?,description=?,adapter=?,entry_url=?,origin=?,enabled=?,display_order=?,revision=revision+1,updated_at=CURRENT_TIMESTAMP WHERE id=?`,
          name.trim(),
          description,
          adapter,
          url.href,
          url.origin,
          Number(enabled),
          displayOrder,
          key,
        )
      : sql(
          db,
          `INSERT INTO mini_apps(id,name,description,adapter,entry_url,origin,enabled,display_order) VALUES(?,?,?,?,?,?,?,?)`,
          key,
          name.trim(),
          description,
          adapter,
          url.href,
          url.origin,
          Number(enabled),
          displayOrder,
        );
    const [result] = await db.batch([
      statement,
      audit(db, actor, "mini_app.catalog_updated", null, {
        appId: key,
        enabled,
        origin: url.origin,
      }),
    ]);
    if (!result.meta.changes)
      throw new PosError(404, "NOT_FOUND", "Mini app not found");
    return { ok: true as const, data: { saved: true } };
  } catch (e) {
    if (e instanceof PosError)
      return {
        ok: false as const,
        status: e.status,
        error: e.message,
        code: e.code,
      };
    if (String(e).includes("UNIQUE constraint"))
      return {
        ok: false as const,
        status: 409,
        error:
          "The app ID or origin is already used. Each mini app needs its own origin.",
      };
    throw e;
  }
}
export async function handlePosMiniApps(
  context: PosContext,
  request: Request,
  path: string,
  env: Env,
) {
  const { db, identity } = context;
  if (path === "/mini-apps" && request.method === "GET") {
    const apps = (
      await sql(
        db,
        `SELECT a.id,a.name,a.description,a.adapter,a.entry_url AS entryUrl,a.origin,a.revision,g.revision AS grantRevision
      ${joins} WHERE s.token_hash=? AND ${allowed} ORDER BY a.display_order,a.name`,
        identity.token_hash,
      ).all()
    ).results;
    return respond({
      apps: apps.filter((app) =>
        trustedOrigin(
          String(app.origin),
          local(new URL(request.url)),
          env.MINI_APP_ALLOWED_ORIGINS,
        ),
      ),
      online_only: true,
    });
  }
  if (path === "/mini-apps/sessions" && request.method === "DELETE") {
    await db.batch([
      sql(
        db,
        "DELETE FROM mini_app_sessions WHERE parent_token_hash=?",
        identity.token_hash,
      ),
      sql(
        db,
        "DELETE FROM mini_app_launch_codes WHERE parent_token_hash=?",
        identity.token_hash,
      ),
    ]);
    return respond({ revoked: true });
  }
  const match = /^\/mini-apps\/([a-z][a-z0-9-]{1,49})\/launch$/.exec(path);
  if (match && request.method === "POST") {
    const target = await sql(
      db,
      "SELECT origin FROM mini_apps WHERE id=?",
      match[1],
    ).first<{ origin: string }>();
    if (
      !target ||
      !trustedOrigin(
        target.origin,
        local(new URL(request.url)),
        env.MINI_APP_ALLOWED_ORIGINS,
      )
    )
      throw new PosError(
        403,
        "MINI_APP_ORIGIN",
        "This mini-app origin is not configured for this server.",
      );
    const token = secret();
    const result = await sql(
      db,
      `INSERT INTO mini_app_launch_codes(token_hash,parent_token_hash,business_id,branch_id,app_id,app_revision,grant_revision,expires_at)
      SELECT ?,s.token_hash,b.id,br.id,a.id,a.revision,g.revision,MIN(s.expires_at,unixepoch()+30)
      ${joins} WHERE s.token_hash=? AND a.id=? AND ${allowed} RETURNING expires_at`,
      await digest(token),
      identity.token_hash,
      match[1],
    ).first();
    if (!result)
      throw new PosError(
        403,
        "MINI_APP_REVOKED",
        "This mini app is no longer available for this operator and branch.",
      );
    return respond({ code: token, appKey: match[1], expiresIn: 30 });
  }
  throw new PosError(405, "METHOD_NOT_ALLOWED", "Method not allowed");
}
export async function handleMiniAppApi(
  request: Request,
  env: Env,
  execution: ExecutionContext,
) {
  try {
    const url = new URL(request.url),
      match = /^\/api\/mini-apps\/([a-z][a-z0-9-]{1,49})(\/.*)$/.exec(
        url.pathname,
      );
    if (!match) throw new PosError(404, "NOT_FOUND", "Mini app not found");
    const [, key, path] = match;
    const app = await sql(
      env.DB,
      "SELECT origin FROM mini_apps WHERE id=?",
      key,
    ).first<{ origin: string }>();
    if (!app) throw new PosError(404, "NOT_FOUND", "Mini app not found");
    if (!trustedOrigin(app.origin, local(url), env.MINI_APP_ALLOWED_ORIGINS))
      throw new PosError(
        403,
        "MINI_APP_ORIGIN",
        "This mini-app origin is not configured for this server.",
      );
    originCheck(request, app.origin, request.method !== "GET");
    if (path === "/bootstrap" && request.method === "POST") {
      const body = await bodyOf(request, 2000);
      if (typeof body.code !== "string" || !/^[0-9a-f]{64}$/.test(body.code))
        throw new PosError(401, "MINI_APP_CODE", "Invalid launch code");
      const hash = await digest(body.code),
        token = secret();
      const [insert] = await env.DB.batch([
        sql(
          env.DB,
          `INSERT INTO mini_app_sessions(token_hash,parent_token_hash,business_id,branch_id,app_id,app_revision,grant_revision,expires_at)
          SELECT ?,s.token_hash,b.id,br.id,a.id,a.revision,g.revision,MIN(s.expires_at,unixepoch()+900)
          ${childFrom("mini_app_launch_codes")} WHERE c.token_hash=? AND a.id=? AND ${childWhere}`,
          await digest(token),
          hash,
          key,
        ),
        sql(
          env.DB,
          "DELETE FROM mini_app_launch_codes WHERE token_hash=? AND app_id=?",
          hash,
          key,
        ),
      ]);
      if (!insert.meta.changes)
        throw new PosError(
          401,
          "MINI_APP_CODE",
          "Launch code expired, used, or access was revoked. Open the app again from POS.",
        );
      return new Response(
        JSON.stringify({ authenticated: true, expiresIn: 900 }),
        {
          headers: {
            "content-type": "application/json",
            "cache-control": "no-store",
            "set-cookie": cookieHeader(key, app.origin, token, 900),
          },
        },
      );
    }
    const raw =
      request.headers
        .get("cookie")
        ?.split(";")
        .map((v) => v.trim())
        .find((v) => v.startsWith(cookieName(key, app.origin) + "="))
        ?.split("=")[1] ?? "";
    if (!/^[0-9a-f]{64}$/.test(raw))
      throw new PosError(
        401,
        "MINI_APP_SESSION",
        "Open this app from POS to sign in.",
      );
    const hash = await digest(raw);
    const query = `SELECT b.id AS businessId,br.id AS branchId,br.name AS branchName,u.id AS userId,u.display_name AS displayName,
      m.role,a.adapter,b.timezone,b.currency,c.expires_at AS expiresAt ${childFrom("mini_app_sessions")}
      WHERE c.token_hash=? AND a.id=? AND ${childWhere}`;
    const session = await sql(env.DB, query, hash, key).first<{
      userId:string;
      businessId: string;
      branchId: string;
      role: string;
      adapter: string;
      timezone: string;
    }>();
    if (!session)
      throw new PosError(
        401,
        "MINI_APP_REVOKED",
        "Mini-app access expired or was revoked.",
      );
    if (path === "/session" && request.method === "DELETE") {
      await sql(
        env.DB,
        "DELETE FROM mini_app_sessions WHERE token_hash=?",
        hash,
      ).run();
      return new Response("{}", {
        headers: {
          "content-type": "application/json",
          "set-cookie": cookieHeader(key, app.origin, "", 0),
          "cache-control": "no-store",
        },
      });
    }
    if (path === "/session" && request.method === "GET")
      return respond({
        ...session,
        appKey: key,
        canManage: session.role === "owner" || session.role === "manager",
      });
    if (session.adapter === "bookings" && /^\/bookings(?:\/|$)/.test(path)) {
      // Hash is produced by SHA-256, never user-provided SQL. Recheck the live
      // permission inside the guarded booking write and its webhook batch.
      const guard = `EXISTS(SELECT 1 ${childFrom("mini_app_sessions")} WHERE c.token_hash='${hash}' AND ${childWhere} AND m.role IN ('owner','manager'))`;
      return adminBookings(
        request,
        url,
        env,
        "/api/admin" + path,
        session.businessId,
        {
          visible: true,
          canManage: ["owner", "manager"].includes(session.role),
        },
        execution,
        { branchId: session.branchId, guard }, session.userId,
      );
    }
    if (
      session.adapter === "dashboard" &&
      path === "/dashboard" &&
      request.method === "GET"
    ) {
      const date =
        url.searchParams.get("date") ||
        new Intl.DateTimeFormat("en-CA", {
          timeZone: session.timezone,
          year: "numeric",
          month: "2-digit",
          day: "2-digit",
        }).format(new Date());
      if (
        !/^\d{4}-\d{2}-\d{2}$/.test(date) ||
        !Number.isFinite(Date.parse(date))
      )
        throw new PosError(400, "INVALID_DATE", "Choose a valid date");
      return await cachedReportResponse(env.DB, url, session.businessId, ["mini-overview", session.branchId, date],
        () => readSellingOverview(env.DB, session.businessId, date, session.branchId));
    }
    throw new PosError(404, "NOT_FOUND", "This mini-app API is unavailable");
  } catch (e) {
    return errorResponse(e);
  }
}
export async function cleanupMiniApps(db: D1Database) {
  await db.batch([
    sql(db, "DELETE FROM mini_app_launch_codes WHERE expires_at<=unixepoch()"),
    sql(db, "DELETE FROM mini_app_sessions WHERE expires_at<=unixepoch()"),
  ]);
}
