import { computed, ref, watch } from "vue";
import type {
  BookingTable,
  HostBooking,
} from "../../../../../shared/bookingHost";
import { useBookingText } from "./bookingLabels";
import type { Workspace } from "./useBookings";
import { useBookingViewPreference } from "./useBookingViewPreference";
import { useAdminStore } from "../../stores/admin";
import { safeTableLayout } from "../sales/tablePlan";

import { bookingTableSchedule, type TableState } from "./bookingTableSchedule";
export type { PlanTable } from "./bookingTableSchedule";
export function useTableStateLabel() {
  const { t } = useBookingText();
  return (state: TableState) =>
    ({
      available: t("Available", "ទំនេរ"),
      booked: t("Reserved", "បានកក់"),
      occupied: t("Occupied", "កំពុងប្រើប្រាស់"),
    })[state];
}

function layoutFor(raw: string | null, tables: BookingTable[]) {
  try {
    return raw ? safeTableLayout(JSON.parse(raw), tables) : null;
  } catch {
    return null;
  }
}

export function useBookingTablePlan(w: Workspace) {
  const view = useBookingViewPreference("tablePlan.view", ["grid", "floor"] as const, "grid");
  const allAreas = "@all";
  const group = ref(allAreas);
  const search = ref("");
  const filter = ref<TableState | "">("");
  const store = useAdminStore();
  const areas = computed(() =>
    w.resources.value.groups.flatMap((g) => {
      const tables = w.resources.value.tables.filter(
        (table) => table.groupId === g.id,
      );
      return tables.length
        ? [{ ...g, tables, layout: layoutFor(g.layout, tables) }]
        : [];
    }),
  );
  const selectedArea = computed({
    get() {
      if (areas.value.some((g) => g.id === group.value)) return group.value;
      if (view.value === "floor")
        return (
          (areas.value.find((g) => g.layout?.tables.length) || areas.value[0])
            ?.id || allAreas
        );
      return allAreas;
    },
    set(id: string) {
      group.value = id;
    },
  });
  watch(w.branch, () => {
    group.value = allAreas;
    filter.value = "";
    search.value = "";
  });
  const byTable = computed(() => {
    const result = new Map<string, HostBooking[]>();
    const active = w.records.value.filter(
      (b) =>
        b.branchId === w.branch.value &&
        ["requested", "confirmed", "checked_in"].includes(b.status),
    );
    active.sort(
      (a, b) =>
        a.arrivalAt.localeCompare(b.arrivalAt) || a.id.localeCompare(b.id),
    );
    for (const booking of active) {
      for (const id of new Set([booking.tableId, ...booking.extraTables])) {
        if (!id) continue;
        if (!result.has(id)) result.set(id, []);
        result.get(id)!.push(booking);
      }
    }
    return result;
  });
  const tables = computed(() => {
    const now = new Date(w.anchor.value).toISOString();
    const futureDay =
      w.planDate.value !== w.today.value ? w.planDate.value : undefined;
    return w.resources.value.tables.map((table) =>
      bookingTableSchedule(
        table,
        byTable.value.get(table.id) || [],
        now,
        w.timezone.value,
        futureDay,
      ),
    );
  });
  const searched = computed(() => {
    const needle = search.value.trim().toLocaleLowerCase();
    return tables.value.filter(
      (table) =>
        (selectedArea.value === allAreas ||
          table.groupId === selectedArea.value) &&
        (!needle ||
          table.label.toLocaleLowerCase().includes(needle) ||
          [...table.current, ...table.upcoming].some((b) =>
            b.guestName.toLocaleLowerCase().includes(needle) || b.guestPhone.includes(needle),
          )),
    );
  });
  const counts = computed(() => {
    const result = {
      all: searched.value.length,
      available: 0,
      booked: 0,
      occupied: 0,
    };
    for (const table of searched.value) result[table.state]++;
    return result;
  });
  const bookingCounts = computed(() => {
    const arrivals = w.records.value.filter(
      (booking) =>
        booking.branchId === w.branch.value &&
        booking.arrivalDate === w.planDate.value &&
        !["cancelled", "declined", "no_show"].includes(booking.status),
    );
    return {
      arrivals: arrivals.length,
      unassigned: arrivals.filter((booking) => !booking.tableId).length,
    };
  });
  function openBookings(onlyUnassigned: boolean) {
    w.open("list", {
      branchId: w.branch.value,
      from: w.planDate.value,
      to: w.planDate.value,
      metric: "expected",
      ...(onlyUnassigned ? { assigned: "no" } : {}),
    });
  }
  const sections = computed(() => {
    const visible = new Map(
      searched.value
        .filter((t) => !filter.value || t.state === filter.value)
        .map((t) => [t.id, t]),
    );
    return areas.value.flatMap((area) => {
      const items = area.tables.flatMap((t) =>
        visible.has(t.id) ? [visible.get(t.id)!] : [],
      );
      if (!items.length) return [];
      const placed =
        view.value === "floor"
          ? (area.layout?.tables || []).flatMap((placement) => {
              const table = visible.get(placement.table_id);
              return table ? [{ placement, table }] : [];
            })
          : [];
      const placedIds = new Set(placed.map((p) => p.table.id));
      return [
        {
          ...area,
          items,
          placed,
          cards: items.filter((table) => !placedIds.has(table.id)),
        },
      ];
    });
  });
  const image = ref(""),
    imageFailed = ref(false);
  const imagePath = computed(() => {
    if (view.value !== "floor") return "";
    const area = areas.value.find((g) => g.id === selectedArea.value);
    const id = area?.layout?.canvas.image?.id;
    return area && id
      ? "/api/admin/bookings/workspace/floor/" +
          encodeURIComponent(area.id) +
          "/" +
          encodeURIComponent(id)
      : "";
  });
  watch(
    imagePath,
    async (path, _, cleanup) => {
      let valid = true,
        url = "";
      cleanup(() => {
        valid = false;
        if (url) URL.revokeObjectURL(url);
      });
      image.value = "";
      imageFailed.value = false;
      if (!path) return;
      try {
        const blob = await store.request(path, {}, "blob");
        if (valid) image.value = url = URL.createObjectURL(blob);
      } catch {
        if (valid) imageFailed.value = true;
      }
    },
    { immediate: true },
  );
  return {
    view,
    group: selectedArea,
    allAreas,
    areas,
    filter,
    search,
    counts,
    bookingCounts,
    openBookings,
    sections,
    image,
    imageFailed,
  };
}
