// Legacy registers persist merge targets in these exact, server-generated reason prefixes.
export function mergedSaleTargetSql(alias = "s") {
  const target = `CASE
    WHEN ${alias}.reason LIKE 'Merge bill into %' THEN substr(${alias}.reason,length('Merge bill into ')+1)
    WHEN ${alias}.reason LIKE 'Merged back into %' THEN substr(${alias}.reason,length('Merged back into ')+1)
    WHEN ${alias}.reason LIKE 'Merged into %' THEN substr(${alias}.reason,length('Merged into ')+1) END`;
  return `(SELECT target.id FROM sales target WHERE target.id=(${target}) AND target.id<>${alias}.id
    AND target.business_id=${alias}.business_id AND target.branch_id=${alias}.branch_id AND target.profile_id IS ${alias}.profile_id)`;
}
