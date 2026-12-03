type Target = { name: string; where: string };
const fields: Record<string, string> = {
  sales: "sale_series_id", cashier_shifts: "cashier_shift_series_id", working_days: "working_day_series_id",
};
const kinds: Record<string, string> = { sales: "sale", cashier_shifts: "cashier_shift", working_days: "working_day" };

export async function resetNumberingTargets(db: D1Database, businessId: string, branchId: string, scope: string, profileId: string, targets: Target[]) {
  const records = targets.filter(target => Object.hasOwn(fields, target.name));
  const profileScope = (alias: string) => `${alias}.business_id=?1${scope === "branch" ? ` AND ${alias}.branch_id=?2` : ""}${profileId ? ` AND ${alias}.id=?3` : ""}`;
  const references = (alias: string, field: string) => `(json_extract(${alias}.config_json,'$.${field}')=document_series.id
    OR json_extract(${alias}.pending_config_json,'$.${field}')=document_series.id)`;
  const uses = records.map(({ name }) => `(document_series.table_name='${name}' AND (
    EXISTS (SELECT 1 FROM pos_profiles p WHERE ${profileScope("p")} AND ${references("p", fields[name])})
    OR EXISTS (SELECT 1 FROM pos_document_ranges r JOIN pos_profiles p ON p.id=r.profile_id
      WHERE ${profileScope("p")} AND r.branch_id=p.branch_id AND r.series_id=document_series.id AND r.kind='${kinds[name]}')
  ))`).join(" OR ");
  const query = `SELECT id FROM document_series WHERE business_id=?1 AND (${uses}) ORDER BY id LIMIT 101`;
  const bindings = query.includes("?3") ? [businessId, branchId, profileId] : query.includes("?2") ? [businessId, branchId] : [businessId];
  const series = (await db.prepare(query).bind(...bindings).all<{ id: string }>()).results;
  if (series.length > 100) return null;
  // These IDs come from this business's database rows. Quote each literal and
  // freeze the plan; the signed snapshots and transaction checks verify it.
  const ids = series.length ? series.map(({ id }) => `'${id.replaceAll("'", "''")}'`).join(",") : "NULL";
  const seriesWhere = `business_id=?1 AND id IN (${ids})`;
  const rangeWhere = `series_id IN (${ids})
    AND profile_id IN (SELECT p.id FROM pos_profiles p WHERE ${profileScope("p")})
    AND branch_id IN (SELECT id FROM branches WHERE business_id=?1${scope === "branch" ? " AND id=?2" : ""})`;
  const affectedProfiles = `EXISTS (SELECT 1 FROM document_series WHERE ${seriesWhere} AND (
    ${records.map(({ name }) => references("pos_profiles", fields[name])).join(" OR ")}
  )) AND ${profileScope("pos_profiles")}`;
  const checks = records.flatMap(({ name, where }) => {
    const field = fields[name];
    const usingProfiles = `SELECT p.id FROM pos_profiles p WHERE p.business_id=?1 AND (${references("p", field)}
      OR EXISTS (SELECT 1 FROM pos_document_ranges r WHERE r.profile_id=p.id AND r.series_id=document_series.id))`;
    const remainingUse = name === "working_days"
      ? `branch_id IN (SELECT branch_id FROM pos_profiles WHERE id IN (${usingProfiles}))`
      : `profile_id IN (${usingProfiles})`;
    return [`NOT EXISTS (SELECT 1 FROM document_series WHERE ${seriesWhere} AND table_name='${name}' AND (
      EXISTS (SELECT 1 FROM pos_profiles p WHERE ${references("p", field)} AND NOT (${profileScope("p")}))
      OR EXISTS (SELECT 1 FROM pos_document_ranges r WHERE r.series_id=document_series.id
        AND NOT (r.profile_id IN (SELECT p.id FROM pos_profiles p WHERE ${profileScope("p")})
          AND r.branch_id IN (SELECT id FROM branches WHERE business_id=?1${scope === "branch" ? " AND id=?2" : ""})))
      OR EXISTS (SELECT 1 FROM ${name} WHERE business_id=?1 AND document_number IS NOT NULL
        AND ${remainingUse} AND (${where}) IS NOT TRUE)
    ))`];
  });
  const commands = targets.find(target => target.name === "pos_commands");
  const recoveries = targets.find(target => target.name === "pos_store_recoveries");
  if (commands && recoveries) {
    commands.where = `(${commands.where}) OR (business_id=?1 AND EXISTS (
      SELECT 1 FROM json_tree(pos_commands.response_json) response CROSS JOIN pos_document_ranges
      WHERE response.type='text' AND pos_document_ranges.id=response.atom AND pos_document_ranges.profile_id=pos_commands.profile_id AND (${rangeWhere})
    ))`;
    recoveries.where = `business_id=?1 AND EXISTS (SELECT 1 FROM pos_commands WHERE (${commands.where})
      AND pos_commands.profile_id=pos_store_recoveries.profile_id AND pos_commands.idempotency_key=pos_store_recoveries.command_id)`;
  }
  targets.push({ name: "pos_document_ranges", where: rangeWhere },
    { name: "pos_profiles", where: affectedProfiles }, { name: "document_series", where: seriesWhere });
  return checks;
}
