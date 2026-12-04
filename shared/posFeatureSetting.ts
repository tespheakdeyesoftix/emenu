export const posFeatureKeys = ["booking", "online_order", "customer_display", "manage"] as const;

export type PosFeatureSetting = Record<(typeof posFeatureKeys)[number], boolean>;

export function readPosFeatureSetting(json: string): PosFeatureSetting {
  const saved = JSON.parse(json) as Partial<PosFeatureSetting>;
  return {
    booking: saved.booking !== false,
    online_order: saved.online_order !== false,
    customer_display: saved.customer_display !== false,
    manage: saved.manage !== false,
  };
}

export function parsePosFeaturePatch(input: unknown): Partial<PosFeatureSetting> | null {
  if (!input || typeof input !== "object" || Array.isArray(input)) return null;
  const entries = Object.entries(input);
  return entries.length && entries.every(([key, enabled]) =>
    posFeatureKeys.some(feature => feature === key) && typeof enabled === "boolean")
    ? Object.fromEntries(entries)
    : null;
}
