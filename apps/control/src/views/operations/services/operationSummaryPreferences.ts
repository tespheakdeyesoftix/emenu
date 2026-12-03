export const operationSummarySectionKeys = [
  "header",
  "metadata",
  "summary",
  "revenue",
  "payments",
  "transactions",
  "voids",
] as const;
export type OperationSummarySection =
  (typeof operationSummarySectionKeys)[number];
export type OperationSummaryVisibility = Record<
  OperationSummarySection,
  boolean
>;
export const defaultOperationSummaryVisibility =
  (): OperationSummaryVisibility =>
    Object.fromEntries(
      operationSummarySectionKeys.map((key) => [key, true]),
    ) as OperationSummaryVisibility;
export function normalizeOperationSummaryVisibility(
  value: unknown,
): OperationSummaryVisibility {
  const defaults = defaultOperationSummaryVisibility();
  if (!value || typeof value !== "object" || Array.isArray(value))
    return defaults;
  for (const key of operationSummarySectionKeys) {
    const v = (value as Partial<OperationSummaryVisibility>)[key];
    if (typeof v === "boolean") defaults[key] = v;
  }
  // A content section must remain visible; header/details alone would hide all results.
  if (
    !operationSummarySectionKeys.some(
      (key) => !["header", "metadata"].includes(key) && defaults[key],
    )
  )
    defaults.summary = true;
  return defaults;
}
export const operationSummaryPreferencesKey = (
  businessId: string,
  userId: string,
) =>
  businessId && userId
    ? `operation-sale-summary-sections-v1:${businessId}:${userId}`
    : "";
