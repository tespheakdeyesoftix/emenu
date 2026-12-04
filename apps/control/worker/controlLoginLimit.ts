const windowSeconds = 600;
const encoder = new TextEncoder();
async function bucket(value: string) {
  const hash = await crypto.subtle.digest("SHA-256", encoder.encode(value));
  return Array.from(new Uint8Array(hash), (value) =>
    value.toString(16).padStart(2, "0"),
  ).join("");
}

// Hash account/IP keys; never store passwords, proofs or raw identifiers.
// D1 batch increments all buckets atomically, including concurrent requests.
export async function controlLoginRetryAfter(
  db: D1Database,
  request: Request,
  identifier: string,
) {
  const address = request.headers.get("cf-connecting-ip") ?? "local";
  const limits = [120, 20, 200];
  const keys = await Promise.all([
    bucket("control:address:" + address),
    bucket("control:account-address:" + JSON.stringify([identifier, address])),
    bucket("control:account:" + identifier),
  ]);
  const now = Math.floor(Date.now() / 1000);
  const start = now - (now % windowSeconds);
  const results = await db.batch<{ attempts: number }>(
    keys.map((key, index) =>
      db
        .prepare(
          `
    INSERT INTO auth_login_limits(bucket,window_start,attempts) VALUES (?,?,1)
    ON CONFLICT(bucket) DO UPDATE SET attempts=CASE
      WHEN auth_login_limits.window_start=excluded.window_start THEN min(auth_login_limits.attempts+1,?)
      ELSE 1 END,window_start=excluded.window_start RETURNING attempts`,
        )
        .bind(key, start, limits[index] + 1),
    ),
  );
  return results.some(
    (result, index) => result.results[0].attempts > limits[index],
  )
    ? start + windowSeconds - now
    : null;
}
