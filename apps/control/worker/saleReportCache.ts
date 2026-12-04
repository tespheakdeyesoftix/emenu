import { digest, respond, sql } from "./posApiCore";
import { branchScopeKey } from "./branchAccess";

// A write to report inputs clears the token in the same D1 transaction.
// Concurrent misses can only publish under the token they started with.
export async function reportToken(db: D1Database, businessId: string, historyThrough?: string) {
  if (historyThrough) {
    // Expand the protected range before calculating a previously unseen period.
    // Later-day checkouts can continue without expiring completed-date reports.
    return await sql(db, `SELECT sale_report_history_token FROM businesses
      WHERE id=? AND sale_report_history_through>=?`, businessId, historyThrough).first<string>("sale_report_history_token")
      ?? await sql(db, `UPDATE businesses SET sale_report_history_token=coalesce(sale_report_history_token,?),
        sale_report_history_through=max(coalesce(sale_report_history_through,''),?)
        WHERE id=? RETURNING sale_report_history_token`, crypto.randomUUID(), historyThrough, businessId)
        .first<string>("sale_report_history_token");
  }
  return await sql(db, "SELECT sale_report_token FROM businesses WHERE id=?", businessId)
    .first<string>("sale_report_token") ?? await sql(db, `UPDATE businesses
      SET sale_report_token=coalesce(sale_report_token,?) WHERE id=? RETURNING sale_report_token`,
      crypto.randomUUID(), businessId).first<string>("sale_report_token");
}

type CacheRevision = string | (() => Promise<string | null>);
async function reportCacheEntry(db: D1Database, url: URL, businessId: string, parts: unknown[], revision?: CacheRevision) {
  try {
    const token = typeof revision === "function" ? await revision() : await reportToken(db, businessId, revision);
    if (!token) return;
    const hash = await digest(JSON.stringify([businessId, token, branchScopeKey(db), ...parts]));
    const key = new Request(new URL("/.internal/sale-reports/" + hash, url.origin));
    const cache = await caches.open("private-sale-reports-v1");
    return { cache, key, hit: await cache.match(key) };
  } catch {
    // Reads can proceed directly when cache metadata or the cache is unavailable.
    return;
  }
}

type Entry = Awaited<ReturnType<typeof reportCacheEntry>>;

async function store(entry: NonNullable<Entry>, response: Response) {
  try {
    await entry.cache.put(entry.key, new Response(response.body, {
      headers: { "Content-Type": "application/json", "Cache-Control": "max-age=86400" },
    }));
    return true;
  } catch {
    // The originating request can still use its calculated report.
    return false;
  }
}

// Only the internal named cache sees a cacheable response. Client responses keep
// private, no-store and pass through the normal session and page checks each time.
export async function cachedReportResponse(
  db: D1Database, url: URL, businessId: string, parts: unknown[], load: () => Promise<Response>,
  revision?: CacheRevision,
) {
  const entry = await reportCacheEntry(db, url, businessId, parts, revision);
  if (entry?.hit) return new Response(entry.hit.body, {
    headers: { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "private, no-store", "X-Report-Cache": "HIT" },
  });
  const response = await load();
  const stored = entry && response.status === 200 && await store(entry, response.clone());
  response.headers.set("X-Report-Cache", stored ? "MISS" : "BYPASS");
  return response;
}

// Keep the full aggregation available to paging, sorting and exports, while
// returning the original in-memory value on the first request.
export async function cachedReportData<T>(
  db: D1Database, url: URL, businessId: string, parts: unknown[], load: () => Promise<T>,
  canStore: (value: T) => boolean = () => true,
  revision?: CacheRevision,
) {
  const entry = await reportCacheEntry(db, url, businessId, parts, revision);
  if (entry?.hit) return { data: await entry.hit.json<T>(), status: "HIT" };
  const data = await load();
  const stored = entry && canStore(data) && await store(entry, respond(data));
  return { data, status: stored ? "MISS" : "BYPASS" };
}
