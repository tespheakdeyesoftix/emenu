import type { Env } from "./index";
import type { OfflineServerPreview } from "../../../shared/posOfflineRecovery";

const encoder = new TextEncoder();
const duration = 15 * 60_000;
const ok = (data: unknown) => ({ ok: true as const, data });
const fail = (status: number, error: string, code?: string) => ({
  ok: false as const,
  status,
  error,
  ...(code ? { code } : {}),
});
// The JSON is both the downloadable assignment backup and the transaction's
// concurrency guard. Never include session tokens, token hashes or private keys.
const snapshotQuery = `SELECT json_object(
  'businessId',b.id,'businessName',b.name,'branchId',br.id,'branchName',br.name,
  'authority',json((SELECT json_object('deviceId',a.device_id,'publicKey',a.public_key,
    'epoch',a.epoch,'lastSequence',a.last_sequence,'timezone',a.timezone,
    'enrolledAt',a.enrolled_at,'enrolledBy',a.enrolled_by)
    FROM pos_store_authorities a WHERE a.business_id=b.id AND a.branch_id=br.id)),
  'credentials',json((SELECT json_group_array(json(value) ORDER BY credentialId) FROM (
    SELECT d.id AS credentialId,json_object('id',d.id,'profileId',p.id,'profileName',p.name,
      'userId',d.user_id,'deviceName',d.device_name,'publicKey',d.public_key,
      'createdAt',d.created_at,'lastUsedAt',d.last_used_at) AS value
    FROM pos_device_credentials d JOIN pos_profiles p ON p.business_id=d.business_id AND p.id=d.profile_id
    JOIN pos_store_authorities a ON a.business_id=d.business_id AND a.branch_id=p.branch_id
      AND a.device_id=d.device_id AND (a.public_key IS NULL OR a.public_key=d.public_key)
    WHERE d.business_id=b.id AND p.branch_id=br.id AND d.revoked_at IS NULL
  ))),
  'activity',json_object(
    'workingDays',(SELECT count(*) FROM working_days WHERE business_id=b.id AND branch_id=br.id AND closed_at IS NULL),
    'cashierShifts',(SELECT count(*) FROM cashier_shifts WHERE business_id=b.id AND branch_id=br.id AND closed_at IS NULL),
    'unpaidBills',(SELECT count(*) FROM sales WHERE business_id=b.id AND branch_id=br.id AND status IN ('open','submitted','bill_requested'))
  )) AS snapshot FROM branches br JOIN businesses b ON b.id=br.business_id WHERE b.id=?1 AND br.id=?2`;

type Snapshot = Omit<OfflineServerPreview, "token" | "expiresAt">;
async function signature(
  secret: string,
  actor: string,
  snapshot: string,
  expiresAt: number,
  proof?: string,
) {
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"],
  );
  const bytes = encoder.encode(
    JSON.stringify(["offline-server-reset-v1", actor, expiresAt, snapshot]),
  );
  if (proof)
    return crypto.subtle.verify(
      "HMAC",
      key,
      Uint8Array.from(proof.match(/../g) ?? [], (v) => parseInt(v, 16)),
      bytes,
    );
  const signed = await crypto.subtle.sign("HMAC", key, bytes);
  return Array.from(new Uint8Array(signed), (v) =>
    v.toString(16).padStart(2, "0"),
  ).join("");
}
export async function recoverOfflineServer(
  env: Env,
  actor: string,
  businessId: string,
  branchId: string,
  action: "preview" | "reset",
  input: Record<string, unknown>,
) {
  if (!env.AUTH_PEPPER || env.AUTH_PEPPER.length < 32)
    return fail(503, "Server authentication is not configured");
  const snapshot = await env.DB.prepare(snapshotQuery)
    .bind(businessId, branchId)
    .first<string>("snapshot");
  if (!snapshot) return fail(404, "Branch not found");
  const data = JSON.parse(snapshot) as Snapshot;
  const expiresAt = Date.now() + duration;
  if (action === "preview")
    return ok({
      ...data,
      expiresAt,
      token: data.authority
        ? `${expiresAt}.${await signature(env.AUTH_PEPPER, actor, snapshot, expiresAt)}`
        : null,
    } satisfies OfflineServerPreview);
  if (input.confirmation !== data.branchName)
    return fail(400, "Type the exact branch name to confirm");
  if (input.backupSaved !== true)
    return fail(400, "Download and save the assignment backup first");
  if (input.acknowledgeUnsyncedData !== true)
    return fail(
      400,
      "Confirm that sales stored only on the lost device cannot be recovered by this reset",
    );
  const active = Object.values(data.activity).some((value) => value > 0);
  if (active && input.acknowledgeOpenActivity !== true)
    return fail(
      400,
      "Confirm that open working days, shifts and unpaid bills must be resolved before setting up the replacement server",
    );
  if (
    typeof input.reason !== "string" ||
    !input.reason.trim() ||
    input.reason.length > 500
  )
    return fail(400, "Enter a reset reason (up to 500 characters)");
  const proof =
    typeof input.token === "string"
      ? /^(\d{13})\.([a-f0-9]{64})$/.exec(input.token)
      : null;
  const stale = () =>
    fail(
      409,
      "The assignment or branch activity changed, or the backup expired. Refresh and download a new backup.",
      "OFFLINE_SERVER_RESET_STALE",
    );
  if (
    !data.authority ||
    !proof ||
    Number(proof[1]) <= Date.now() ||
    Number(proof[1]) > expiresAt ||
    !(await signature(
      env.AUTH_PEPPER,
      actor,
      snapshot,
      Number(proof[1]),
      proof[2],
    ))
  )
    return stale();
  const auditId = "aud_" + crypto.randomUUID().replaceAll("-", "");
  const ids = JSON.stringify(
    data.credentials.map((credential) => credential.id),
  );
  const guard =
    "EXISTS(SELECT 1 FROM super_admin_audit_log WHERE id=?3 AND business_id=?1)";
  const scopedIds = `SELECT d.id FROM pos_device_credentials d JOIN pos_profiles p ON p.id=d.profile_id AND p.business_id=d.business_id
    WHERE d.business_id=?1 AND p.branch_id=?2 AND d.id IN (SELECT value FROM json_each(?4))`;
  const audit = env.DB.prepare(
    `INSERT INTO super_admin_audit_log(id,actor_email,action,business_id,details_json)
    SELECT ?3,?4,'branch.offline_server_reset',?1,?5 WHERE ?6=(${snapshotQuery})`,
  ).bind(
    businessId,
    branchId,
    auditId,
    actor,
    JSON.stringify({
      branchId,
      branchName: data.branchName,
      reason: input.reason.trim(),
      assignmentBackup: data.authority,
      revokedCredentialIds: data.credentials.map((d) => d.id),
      activity: data.activity,
      acknowledgedUnsyncedData: true,
      acknowledgedOpenActivity: active,
    }),
    snapshot,
  );
  // Gate every write on the freshly inserted audit row. D1 batch runs this
  // snapshot check, all revocations, and assignment removal atomically.
  const result = await env.DB.batch([
    audit,
    env.DB.prepare(
      `DELETE FROM pos_device_proofs WHERE credential_id IN (${scopedIds}) AND ${guard}`,
    ).bind(businessId, branchId, auditId, ids),
    env.DB.prepare(
      `DELETE FROM pos_sessions WHERE business_id=?1 AND device_credential_id IN (${scopedIds}) AND ${guard}`,
    ).bind(businessId, branchId, auditId, ids),
    env.DB.prepare(
      `UPDATE pos_device_credentials SET revoked_at=unixepoch()
      WHERE business_id=?1 AND id IN (${scopedIds}) AND revoked_at IS NULL AND ${guard}`,
    ).bind(businessId, branchId, auditId, ids),
    env.DB.prepare(
      `DELETE FROM pos_store_authorities WHERE business_id=?1 AND branch_id=?2 AND ${guard}`,
    ).bind(businessId, branchId, auditId),
  ]);
  if (!result[0].meta.changes) return stale();
  return ok({ auditId, revokedCredentials: result[3].meta.changes });
}
