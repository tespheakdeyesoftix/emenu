import type { Env } from "./index";
import { activeDeviceSession, bodyOf, digest, PosError, respond, sql, type PosIdentity } from "./posApiCore";
import { posPlanEnabled } from "./subscriptionPlans";

function secret() {
  return [...crypto.getRandomValues(new Uint8Array(32))]
    .map(byte => byte.toString(16).padStart(2, "0")).join("");
}

function adminOrigin(request: Request, env: Env) {
  const api = new URL(request.url);
  if (api.protocol === "http:" && ["localhost", "127.0.0.1", "[::1]"].includes(api.hostname))
    return "http://localhost:5173";
  return new URL(env.ADMIN_APP_URL || "https://angkor-emenu-admin.pages.dev").origin;
}

export async function openSetupAdmin(request: Request, env: Env, owner: PosIdentity) {
  if (owner.role !== "owner" || owner.profile_id !== null)
    throw new PosError(403, "OWNER_REQUIRED", "Sign in as the business owner to set up the register.");
  if (request.method === "DELETE") {
    await env.DB.batch([
      sql(env.DB, "UPDATE pos_sessions SET admin_code_hash=NULL,admin_code_until=NULL WHERE token_hash=?", owner.token_hash),
      sql(env.DB, "DELETE FROM sessions WHERE id=?", "pos_setup_" + owner.token_hash),
    ]);
    return respond({ ok: true });
  }
  const { origin } = await bodyOf(request);
  if (origin !== adminOrigin(request, env))
    throw new PosError(403, "ADMIN_ORIGIN_MISMATCH", "The configured admin origin does not match this server.");
  const code = secret();
  const issued = await sql(env.DB, `UPDATE pos_sessions SET admin_code_hash=?,admin_code_until=unixepoch()+60
    WHERE token_hash=? AND owner_activation=1 AND profile_id IS NULL AND issued_by_device=0 AND expires_at>unixepoch()`,
    await digest(code), owner.token_hash).run();
  if (!issued.meta.changes) throw new PosError(401, "SIGN_IN_REQUIRED", "Sign in to set up the register.");
  return respond({ code });
}

// Settings handoffs require a password-backed POS profile session belonging
// to the current business member. Reuse this check when serving Admin APIs.
const eligibleOperator = `s.profile_id IS NOT NULL AND s.issued_by_device=0
  AND m.role IN ('owner','manager') AND s.expires_at>unixepoch()
  AND ${activeDeviceSession}
  AND EXISTS (SELECT 1 FROM pos_profiles p JOIN branches branch ON branch.id=p.branch_id
    WHERE p.id=s.profile_id AND p.business_id=s.business_id AND p.is_active=1 AND branch.is_active=1)`;

export function isCustomerControlSession(auth: { role: string; sessionType: string }) {
  return auth.sessionType === "customer" || (auth.sessionType === "pos_control" && auth.role === "owner");
}

export const liveControlParent = `EXISTS (
  SELECT 1 FROM pos_sessions parent JOIN users u ON u.id=parent.user_id
  WHERE parent.token_hash=substr(s.id,length('pos_control_')+1,64)
    AND parent.user_id=s.user_id AND parent.business_id=s.business_id
    AND parent.credential_version=u.password_salt
    AND ${eligibleOperator.replaceAll("s.", "parent.")}
    AND ${posPlanEnabled("parent.business_id")}
)`;

export async function openOperatorAdmin(request: Request, env: Env, actor: PosIdentity) {
  if (!actor.profile_id || !["owner", "manager"].includes(actor.role))
    throw new PosError(403, "PERMISSION_DENIED", "Admin Control requires an owner or manager.");
  const body = await bodyOf(request);
  if (request.method === "DELETE") {
    if (typeof body.code !== "string" || !/^[a-f0-9]{64}$/.test(body.code))
      throw new PosError(400, "INVALID_HANDOFF", "Invalid handoff.");
    const hash = await digest(body.code);
    await env.DB.batch([
      sql(env.DB, "UPDATE pos_sessions SET admin_code_hash=NULL,admin_code_until=NULL WHERE token_hash=? AND admin_code_hash=?", actor.token_hash, hash),
      sql(env.DB, "DELETE FROM sessions WHERE id=?", "pos_control_" + actor.token_hash + "_" + hash),
    ]);
    return respond({ ok: true });
  }
  if (body.origin !== adminOrigin(request, env))
    throw new PosError(403, "ADMIN_ORIGIN_MISMATCH", "Check the configured Admin Control URL.");
  const code = secret();
  if (body.operator_id !== actor.user_id || body.business_id !== actor.business_id || body.profile_id !== actor.profile_id)
    throw new PosError(403, "WRONG_REGISTER_SESSION", "The POS operator or register has changed.");
  const result = await sql(env.DB, `UPDATE pos_sessions SET admin_code_hash=?,admin_code_until=unixepoch()+60
    WHERE token_hash=? AND issued_by_device=0 AND profile_id IS NOT NULL AND expires_at>unixepoch()`,
    await digest(code), actor.token_hash).run();
  if (!result.meta.changes) throw new PosError(401, "PASSWORD_SESSION_REQUIRED", "Sign in to POS with your password.");
  return respond({ code });
}

export async function redeemSetupAdmin(request: Request, env: Env, fromSettings = false) {
  const { code } = await bodyOf(request);
  if (request.headers.get("Origin") !== adminOrigin(request, env) ||
      typeof code !== "string" || !/^[a-f0-9]{64}$/.test(code))
    throw new PosError(401, "INVALID_HANDOFF", "Sign in to Admin Control.");
  const hash = await digest(code);
  const token = secret();
  // Choose the grant policy from the endpoint, then consume the code atomically.
  const eligibility = fromSettings ? eligibleOperator :
    "s.owner_activation=1 AND s.profile_id IS NULL AND s.issued_by_device=0 AND m.role='owner'";
  const id = fromSettings ? "'pos_control_' || s.token_hash || '_' || s.admin_code_hash" : "'pos_setup_' || s.token_hash";
  const expiry = fromSettings ? "min(s.expires_at,unixepoch()+3600)" : "s.expires_at";
  const [session] = await env.DB.batch([
    sql(env.DB, `INSERT OR REPLACE INTO sessions(id,user_id,business_id,token_hash,expires_at,session_type)
      SELECT ${id},s.user_id,b.id,?,datetime(${expiry},'unixepoch'),?
      FROM pos_sessions s JOIN memberships m ON m.user_id=s.user_id AND m.business_id=s.business_id
      JOIN businesses b ON b.id=m.business_id AND b.is_active=1
      JOIN users u ON u.id=m.user_id AND u.password_salt=s.credential_version
      WHERE s.admin_code_hash=? AND s.admin_code_until>unixepoch() AND s.expires_at>unixepoch()
        AND ${eligibility} AND ${posPlanEnabled("b.id")}`,
      await digest(token), fromSettings ? "pos_control" : "customer", hash),
    sql(env.DB, "UPDATE pos_sessions SET admin_code_hash=NULL,admin_code_until=NULL WHERE admin_code_hash=?", hash),
  ]);
  if (!session.meta.changes) throw new PosError(401, "INVALID_HANDOFF", "Sign in to Admin Control.");
  return respond({ token });
}
