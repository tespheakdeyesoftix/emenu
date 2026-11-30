export type RevenueGroup = { id: string; name: string; enabled: boolean };
export const defaultRevenueGroups: readonly RevenueGroup[] = [
  { id: "general", name: "General", enabled: true },
];
