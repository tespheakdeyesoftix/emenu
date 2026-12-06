import { recordId, sql } from "./posApiCore";
import { cachedReportResponse } from "./saleReportCache";

type SellingList = "sales" | "pending" | "plan" | "plan-paid" | "filters";

export async function sellingListRevision(db: D1Database, business: string, branch: string, kind: SellingList) {
  const read = sql(db, `SELECT token FROM selling_list_revisions WHERE business_id=? AND branch_scope=? AND kind=?`,
    business, branch, kind);
  const existing = await read.first<string>("token");
  if (existing) return existing;
  const [, current] = await db.batch<{ token: string }>([
    sql(db, `INSERT OR IGNORE INTO selling_list_revisions(business_id,branch_scope,kind,token)
      SELECT id,?2,?3,?4 FROM businesses WHERE id=?1 AND
      (?2='' OR EXISTS(SELECT 1 FROM branches WHERE business_id=?1 AND id=?2))`,
      business, branch, kind, crypto.randomUUID()),
    read,
  ]);
  return current.results[0]?.token ?? null;
}

export function cachedSellingList(db: D1Database, url: URL, business: string, load: () => Promise<Response>) {
  const branch = url.searchParams.get("branch_id") ?? "";
  if (branch) recordId(branch, "branch_id");
  const params = new URLSearchParams(url.searchParams);
  params.sort();
  const kind = params.get("scope") === "pending" ? "pending" : "sales";
  return cachedReportResponse(db, url, business, ["selling-list-v2", params.toString()], load,
    () => sellingListRevision(db, business, branch, kind));
}
