export const workspaceActivityGroups = [
  "pendingSales",
  "todaysBookings",
  "ordersToAccept",
] as const;

export const workspaceBannerMaxBytes = 800 * 1024;

export type WorkspaceActivityGroup = (typeof workspaceActivityGroups)[number];
export type WorkspaceHomeCounts = Partial<Record<WorkspaceActivityGroup, number>>;

export type WorkspaceActivityItem = {
  id: string;
  reference: string;
  date: string;
  detail: string;
  status: string;
  time?: string;
  guests?: number;
  amountMinor?: number;
  currency?: "USD" | "KHR";
};

export type WorkspaceHome = {
  branchId: string;
  businessDate: string;
  counts: WorkspaceHomeCounts;
  activity?: Partial<Record<WorkspaceActivityGroup, WorkspaceActivityItem[]>>;
};
