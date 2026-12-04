import type { Env } from "./index";
import { digest } from "./posApiCore";

export function publicMenuVersionStatement(db: D1Database, businessId: string, onlyAfterChanges = false) {
  return db.prepare(`UPDATE businesses SET menu_cache_version=menu_cache_version+1,
    updated_at=CURRENT_TIMESTAMP WHERE id=?${onlyAfterChanges ? " AND changes()>0" : ""}`).bind(businessId);
}

// Use immutable keys. D1 supplies the current revision on each request, so a
// delayed KV write from another location can only populate its own revision.
export async function catalogKey(kind: string, parts: unknown[]) {
  return `catalog:${kind}:${await digest(JSON.stringify(parts))}`;
}

export async function readCachedText(kv: KVNamespace, key: string) {
  try {
    return await kv.get(key);
  } catch {
    console.warn("catalog_cache_read_failed", { kind: key.split(":")[1] });
    return null;
  }
}

export async function writeCachedText(kv: KVNamespace, key: string, body: string) {
  try {
    await kv.put(key, body, { expirationTtl: 86_400 });
  } catch {
    // Concurrent misses can hit KV's per-key write limit.
    console.warn("catalog_cache_write_failed", { kind: key.split(":")[1] });
  }
}

export async function cachedText(kv: KVNamespace, key: string, load: () => Promise<string | null>) {
  const cached = await readCachedText(kv, key);
  if (cached !== null) return { body: cached, status: "HIT" };
  const body = await load();
  if (body !== null) {
    await writeCachedText(kv, key, body);
  }
  return { body, status: "MISS" };
}

export async function cachedJson<T>(kv: KVNamespace, key: string, load: () => Promise<T>): Promise<T> {
  const cached = await readCachedText(kv, key);
  if (cached !== null) return JSON.parse(cached) as T;
  const value = await load();
  await writeCachedText(kv, key, JSON.stringify(value));
  return value;
}

// Between consecutive local schedule boundaries both active prices and banners
// are constant. Re-evaluate the clock even when the D1 revision has not changed.
export async function catalogScheduleWindow(
  env: Env, businessId: string, version: number, localNow: string,
) {
  const key = await catalogKey("schedule-v1", [businessId, version]);
  const boundaries = await cachedJson(env.CATALOG_CACHE, key, async () => {
    const schedules = await env.DB.prepare(`
      SELECT schedule_start_local AS start, schedule_end_local AS end
      FROM price_lists WHERE business_id=?1 AND is_archived=0 AND schedule_enabled=1
      UNION ALL
      SELECT starts_at, ends_at FROM banners WHERE business_id=?1 AND is_active=1
        AND starts_at IS NOT NULL AND ends_at IS NOT NULL`).bind(businessId)
      .all<{ start: string | null; end: string | null }>();
    const boundaries = schedules.results.flatMap(({ start, end }) => start && end ? [start, end] : []);
    return [...new Set(boundaries)].sort();
  });
  for (let i = boundaries.length - 1; i >= 0; i--) {
    if (boundaries[i] <= localNow) return boundaries[i];
  }
  return "";
}
