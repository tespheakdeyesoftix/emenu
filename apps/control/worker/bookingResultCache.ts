import { catalogKey } from "./catalogCache";

export async function bookingResultRevision(db: D1Database, business: string, branch: string) {
  const read = db.prepare("SELECT token FROM booking_schedule_revisions WHERE business_id=? AND branch_scope=?").bind(business, branch);
  const existing = await read.first<string>("token");
  if (existing) return existing;
  const [, current] = await db.batch<{ token: string }>([
    db.prepare(`INSERT OR IGNORE INTO booking_schedule_revisions(business_id,branch_scope,token)
      SELECT id,?2,?3 FROM businesses WHERE id=?1 AND
      (?2='' OR EXISTS(SELECT 1 FROM branches WHERE business_id=?1 AND id=?2))`).bind(business, branch, crypto.randomUUID()),
    read,
  ]);
  return current.results[0]?.token;
}

export type BookingResultScope = { origin: string; business: string; branch: string; revision?: string; permissionScope?: string };

// Only data rows go in the Worker's named cache. The outward response always
// gets its permissions and workspace context from the current request.
export async function cachedBookingResult<T>(
  scope: BookingResultScope | undefined, parts: unknown[], load: () => Promise<T>,
  expiresAt: (data: T) => number = () => Infinity,
): Promise<T> {
  if (!scope?.revision) return load();
  let entry: { cache: Cache; key: Request } | undefined;
  try {
    const hash = await catalogKey("booking-results-v1", [scope.business, scope.branch, scope.revision, scope.permissionScope || "", ...parts]);
    const key = new Request(new URL("/.internal/booking-results/" + hash, scope.origin));
    const cache = await caches.open("private-booking-results-v1");
    entry = { cache, key };
    const hit = await cache.match(key);
    if (hit) {
      const value = await hit.json<T>();
      if (Date.now() < expiresAt(value)) return value;
    }
  } catch {
    // An unavailable edge cache can be repopulated on a later request.
  }
  const value = await load();
  if (entry) {
    const ttl = Math.min(86_400, Math.ceil((expiresAt(value) - Date.now()) / 1000));
    if (ttl > 0) {
      try {
        await entry.cache.put(entry.key, Response.json(value, { headers: { "Cache-Control": "max-age=" + ttl } }));
      } catch {
        // The caller can still use the live result, including an oversized page.
      }
    }
  }
  return value;
}
