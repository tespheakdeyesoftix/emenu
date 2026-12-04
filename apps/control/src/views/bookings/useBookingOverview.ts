import { colorHex, useBookingColors } from "./useBookingColors";
import { computed } from "vue";
import type { Workspace } from "./useBookings";
import { useBookingText } from "./bookingLabels";

export function useBookingOverview(w: Workspace) {
  const { bookingStatusThemes } = useBookingColors();
  const { t, status } = useBookingText();
  const active = computed(() =>
    w.records.value.filter((b) => b.arrivalDate === w.today.value),
  );
  const metrics = computed(() => {
    const day = active.value,
      expected = day.filter(
        (b) => !["cancelled", "declined", "no_show"].includes(b.status),
      );
    return [
      {
        name: t("Today's arrivals", "ការកក់ថ្ងៃនេះ"),
        value: day.length,
        filters: {},
      },
      {
        name: t("Expected guests", "ចំនួនភ្ញៀវរំពឹងទុក"),
        value: expected.reduce((n, b) => n + b.pax, 0),
        filters: { metric: "expected" },
      },
      {
        name: status("requested"),
        value: day.filter((b) => b.status === "requested").length,
        filters: { status: "requested" },
      },
      {
        name: t("Unassigned", "មិនទាន់មានតុ"),
        value: expected.filter((b) => !b.tableId).length,
        filters: { assigned: "no", metric: "expected" },
      },
      {
        name: status("checked_in"),
        value: w.records.value.filter((b) => b.status === "checked_in").length,
        filters: { status: "checked_in", metric: "active" },
      },
      {
        name: t("Overdue checkout", "ហួសម៉ោងចេញ"),
        value: w.records.value.filter(
          (b) =>
            b.status === "checked_in" &&
            b.estimateAt &&
            Date.parse(b.estimateAt) <= w.anchor.value,
        ).length,
        filters: { status: "checked_in", metric: "overdue" },
      },
    ];
  });
  function drill(m: (typeof metrics.value)[number]) {
    const filters: Record<string, string> = { branchId: w.filters.branchId };
    if (!["active", "overdue"].includes(m.filters.metric || ""))
      Object.assign(filters, { from: w.today.value, to: w.today.value });
    for (const [k, v] of Object.entries(m.filters)) if (v) filters[k] = v;
    w.open("list", filters);
  }
  const month = computed(() => w.overview.value?.month);
  const monthCards = computed(() => [
    { label: t("Bookings", "ការកក់"), value: month.value?.bookings, color: "var(--chart-categorical-1)" },
    {
      label: t("Checked in", "បានចូលអង្គុយ"),
      value: month.value?.checkedIn,
      color: colorHex[bookingStatusThemes.value.checked_in],
    },
    {
      label: t("No-shows", "ភ្ញៀវមិនបានមក"),
      value: month.value?.noShows,
      color: colorHex[bookingStatusThemes.value.no_show],
    },
    {
      label: t("Cancelled", "បានលុបចោល"),
      value: month.value?.cancelled,
      color: colorHex[bookingStatusThemes.value.cancelled],
    },
  ]);
  const lists = computed(() => [
    {
      key: "today",
      label: t("Today’s arrivals", "ភ្ញៀវមកដល់ថ្ងៃនេះ"),
      rows: w.records.value
        .filter((b) => b.arrivalDate === w.today.value)
        .slice(0, 8),
    },
    {
      key: "upcoming",
      label: t("Upcoming bookings", "ការកក់នាពេលខាងមុខ"),
      rows: w.overview.value?.upcoming ?? [],
    },
    {
      key: "recent",
      label: t("Recently added", "ការកក់ថ្មីៗ"),
      rows: w.overview.value?.recent ?? [],
    },
  ]);
  return { metrics, drill, monthCards, lists };
}
