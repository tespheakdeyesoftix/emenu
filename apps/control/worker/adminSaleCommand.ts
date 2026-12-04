import {
  conflict,
  digest,
  invalid,
  respond,
  sql,
  type Guard,
  type PosContext,
} from "./posApiCore";
import { posPlanEnabled } from "./subscriptionPlans";
import { liveControlParent } from "./posSetupAdmin";
import { permissionSql } from "./posPermissions";

function canonical(value: unknown): string {
  if (Array.isArray(value)) return "[" + value.map(canonical).join(",") + "]";
  if (value && typeof value === "object")
    return (
      "{" +
      Object.keys(value)
        .sort()
        .map(
          (key) =>
            JSON.stringify(key) +
            ":" +
            canonical((value as Record<string, unknown>)[key]),
        )
        .join(",") +
      "}"
    );
  return JSON.stringify(value);
}
export class AdminSaleCommand {
  private constructor(
    readonly context: PosContext,
    readonly key: string,
    readonly hash: string,
  ) {}
  static async read(
    request: Request,
    context: PosContext,
    body: Record<string, unknown>,
  ) {
    const key = request.headers.get("idempotency-key");
    if (!key || !/^[A-Za-z0-9_-]{8,128}$/.test(key))
      invalid("A valid Idempotency-Key header is required");
    return new AdminSaleCommand(
      context,
      key,
      await digest(
        canonical([
          request.method,
          new URL(request.url).pathname,
          context.identity.user_id,
          body,
        ]),
      ),
    );
  }
  async replay() {
    const row = await sql(
      this.context.db,
      "SELECT request_hash,response_json,response_status FROM admin_sale_commands WHERE business_id=? AND idempotency_key=?",
      this.context.identity.business_id,
      this.key,
    ).first<{
      request_hash: string;
      response_json: string;
      response_status: number;
    }>();
    if (!row) return null;
    if (row.request_hash !== this.hash)
      conflict(
        "This idempotency key belongs to another request",
        "IDEMPOTENCY_CONFLICT",
      );
    return respond(JSON.parse(row.response_json), row.response_status);
  }
  async commit(
    status: number,
    guard: Guard,
    writes: D1PreparedStatement[],
    saleId: string,
  ) {
    const { db, identity, profile, now } = this.context;
    const permissions =
      [...(this.context.requiredPermissions ?? [])]
        .map((key) => permissionSql(key))
        .join(" AND ") || "1";
    const eligible = `EXISTS(SELECT 1 FROM sessions s JOIN memberships m ON m.user_id=s.user_id AND m.business_id=?
      JOIN users u ON u.id=m.user_id JOIN businesses b ON b.id=m.business_id
      JOIN branches branch ON branch.business_id=b.id AND branch.id=? AND branch.is_active=1
      WHERE s.token_hash=? AND s.user_id=? AND s.expires_at>datetime('now')
        AND (s.business_id IS NULL OR s.business_id=b.id)
        AND (s.session_type IN ('customer','support') OR (s.session_type='pos_control' AND m.role='owner' AND ${liveControlParent}))
        AND m.role IN ('owner','manager') AND (b.is_active=1 OR s.session_type='support')
        AND ${posPlanEnabled("b.id")} AND ${permissions}
        AND NOT EXISTS(SELECT 1 FROM json_each(b.disabled_control_pages_json) WHERE value='salesList')
        AND (s.session_type='support' OR NOT EXISTS(SELECT 1 FROM business_subscriptions sub WHERE sub.business_id=b.id
          AND (sub.status IN ('past_due','canceled') OR (sub.current_period_end_at IS NOT NULL AND COALESCE(unixepoch(sub.current_period_end_at),0)<=unixepoch()))))
        AND b.menu_cache_version=?)`;
    try {
      await db.batch([
        sql(
          db,
          `INSERT INTO admin_sale_commands(business_id,idempotency_key,request_hash,actor_id,response_status,state_valid,created_at)
          SELECT ?,?,?,?,?,CASE WHEN ${eligible} AND (${guard.query}) THEN 1 ELSE 0 END,?`,
          identity.business_id,
          this.key,
          this.hash,
          identity.user_id,
          status,
          identity.business_id,
          profile.branch_id,
          identity.token_hash,
          identity.user_id,
          identity.catalog_version,
          ...guard.params,
          now,
        ),
        ...writes,
        sql(
          db,
          `UPDATE admin_sale_commands SET response_json=json_object('id',?) WHERE business_id=? AND idempotency_key=?`,
          saleId,
          identity.business_id,
          this.key,
        ),
      ]);
    } catch (cause) {
      const replay = await this.replay();
      if (replay) return replay;
      throw cause;
    }
    return null;
  }
}
