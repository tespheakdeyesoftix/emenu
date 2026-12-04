import { CalendarCheck, Receipt, ShoppingBag } from "lucide-vue-next";
import type { RouteLocationRaw } from "vue-router";
import type { WorkspaceActivityGroup } from "../../../../shared/workspaceHome";

export const activityAppearance = {
  pendingSales: {
    icon: Receipt,
    tile: "border-amber-200/80 bg-amber-50 text-amber-950",
    iconTile: "bg-amber-100 text-amber-800",
  },
  todaysBookings: {
    icon: CalendarCheck,
    tile: "border-emerald-200/80 bg-emerald-50 text-emerald-950",
    iconTile: "bg-emerald-100 text-emerald-800",
  },
  ordersToAccept: {
    icon: ShoppingBag,
    tile: "border-sky-200/80 bg-sky-50 text-sky-950",
    iconTile: "bg-sky-100 text-sky-800",
  },
};

export function activityRoute(
  group: WorkspaceActivityGroup,
  branchId: string,
  businessDate: string,
  recordId?: string,
): RouteLocationRaw {
  if (group === "pendingSales") {
    return { name: "pendingSales", query: { branch_id: branchId, sale: recordId } };
  }
  if (group === "ordersToAccept") {
    return { name: "orders", query: { branchId, status: "submitted", order: recordId } };
  }
  return {
    name: "bookings",
    params: { bookingId: "list" },
    query: { branchId, from: businessDate, to: businessDate, metric: "expected", booking: recordId },
  };
}
