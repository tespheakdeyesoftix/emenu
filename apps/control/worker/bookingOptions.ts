import type { BookingBranch } from "../../../shared/booking";
import type { BookingArea, BookingTable } from "../../../shared/bookingHost";
import { cachedJson, catalogKey } from "./catalogCache";
import type { Env } from "./index";

// Read the token with the existing branch/access query. After a change, the
// first reader allocates a new key before loading options. A late KV write can
// only populate that reader's generation, even if the branch ID is reused.
export async function cachedBranchTableOptions<T>(
  env: Env, business: string, branch: string, token: string | null, view: string, load: () => Promise<T>,
) {
  const revision = token ?? await env.DB.prepare(`UPDATE branches
    SET table_options_token=coalesce(table_options_token,?) WHERE business_id=? AND id=? RETURNING table_options_token`)
    .bind(crypto.randomUUID(), business, branch).first<string>("table_options_token");
  if (!revision) return load();
  return cachedJson(env.CATALOG_CACHE, await catalogKey("table-options-v1", [business, branch, revision, view]), load);
}

export async function bookingBranches(env: Env, business: string, token: string | null, order: "default" | "name" = "default") {
  const revision = token ?? await env.DB.prepare(`UPDATE businesses
    SET booking_branches_token=coalesce(booking_branches_token,?) WHERE id=? RETURNING booking_branches_token`)
    .bind(crypto.randomUUID(), business).first<string>("booking_branches_token");
  if (!revision) return [];
  const key = await catalogKey("booking-branches-v1", [business, revision]);
  const branches = await cachedJson(env.CATALOG_CACHE, key, async () => {
    const result = await env.DB.prepare(`SELECT br.id,br.name,br.slug,br.is_default AS isDefault,(br.is_active=1 AND coalesce(s.enabled,0)=1) AS enabled
      FROM branches br LEFT JOIN branch_booking_settings s ON s.branch_id=br.id AND s.business_id=br.business_id
      WHERE br.business_id=? ORDER BY br.name,br.id`).bind(business).all<BookingBranch & { enabled: number; isDefault: number }>();
    return result.results;
  });
  if (order === "default") branches.sort((a, b) => b.isDefault - a.isDefault);
  return branches.map(({ id, name, slug, enabled }) => ({ id, name, slug, enabled }));
}

export function bookingTableDirectory(env: Env, business: string, branch: string, token: string | null) {
  return cachedBranchTableOptions(env, business, branch, token, "workspace", async () => {
    const [tables, groups] = await env.DB.batch([
      env.DB.prepare(`SELECT t.id,t.label,t.group_id AS groupId FROM restaurant_tables t JOIN table_groups g
        ON g.id=t.group_id AND g.business_id=t.business_id AND g.branch_id=t.branch_id
        WHERE t.business_id=? AND t.branch_id=? AND t.is_active=1 AND g.is_active=1
        ORDER BY g.sort_order,t.sort_order,t.code,t.id`).bind(business, branch),
      env.DB.prepare(`SELECT id,name,table_layout_config AS layout FROM table_groups
        WHERE business_id=? AND branch_id=? AND is_active=1 ORDER BY sort_order,name,id`).bind(business, branch),
    ]);
    return { tables: tables.results as Pick<BookingTable, "id" | "label" | "groupId">[], groups: groups.results as BookingArea[] };
  });
}
