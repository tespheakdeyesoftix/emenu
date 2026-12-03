export type CategoryDefaults = {
  id: string; parentId?: string | null; defaultRevenueGroup?: string | null; productCodeSeriesId?: string | null;
};
// Callers supply categories from one business. Closest defaults win independently.
export function inheritedCategoryDefaults(categories: readonly CategoryDefaults[], categoryId: string) {
  const byId = new Map(categories.map(category => [category.id, category]));
  const visited = new Set<string>();
  let current = byId.get(categoryId), revenueGroup: string | null = null, productCodeSeriesId: string | null = null;
  while (current && !visited.has(current.id)) {
    visited.add(current.id);
    revenueGroup ||= current.defaultRevenueGroup || null;
    productCodeSeriesId ||= current.productCodeSeriesId || null;
    if (revenueGroup && productCodeSeriesId) break;
    current = current.parentId ? byId.get(current.parentId) : undefined;
  }
  return { revenueGroup, productCodeSeriesId };
}
