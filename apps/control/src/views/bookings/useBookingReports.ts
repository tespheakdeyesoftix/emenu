import { computed, onBeforeUnmount, reactive, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import {
  addBookingDays,
  validBookingDate,
} from "../../../../../shared/booking";
import type { BookingTransactionRow } from "../../../../../shared/bookingHost";
import { useAdminStore } from "../../stores/admin";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../utils/salesTable";
import { useBookingText } from "./bookingLabels";
import type { Workspace } from "./useBookings";
import {
  bookingReportExport,
  bookingReportPrintHtml,
} from "./bookingReportOutput";

export function useBookingReports(w: Workspace) {
  const { t, status } = useBookingText(),
    { locale } = useI18n(),
    store = useAdminStore();
  const sortDir = ref<"asc" | "desc">("asc"),
    page = ref(1),
    pageSize = ref(25),
    expanded = ref(false);
  const exporting = ref(false),
    printing = ref(false),
    outputError = ref(""),
    updatedAt = ref("");
  const controller = new AbortController();
  onBeforeUnmount(() => controller.abort());
  const reportTitle = computed(() => t("Booking Reports", "របាយការណ៍កក់"));
  const title = computed(() => t("Booking transactions", "ប្រតិបត្តិការកក់"));
  const columns = computed(() =>
    [
      { key: "id" as const, label: t("Reference", "លេខកក់"), numeric: false },
      {
        key: "arrivalDate" as const,
        label: t("Arrival", "ពេលមកដល់"),
        numeric: false,
      },
      { key: "guestName" as const, label: t("Guest", "ភ្ញៀវ"), numeric: false },
      {
        key: "branchName" as const,
        label: t("Branch", "សាខា"),
        numeric: false,
      },
      { key: "pax" as const, label: t("Pax", "ចំនួនភ្ញៀវ"), numeric: true },
      { key: "status" as const, label: t("Status", "ស្ថានភាព"), numeric: false },
    ].filter(
      (column) => column.key !== "branchName" || w.branches.value.length > 1,
    ),
  );
  type ColumnKey = (typeof columns.value)[number]["key"];
  const sortBy = ref<ColumnKey>("arrivalDate");
  const formatter = computed(
    () =>
      new Intl.NumberFormat(locale.value === "km" ? "km-KH" : "en-US", {
        maximumFractionDigits: 1,
      }),
  );
  const number = (value: number) => formatter.value.format(value);
  function partyBreakdown(adults: number, children: number) {
    const adultLabel =
      adults === 1 ? t("adult", "មនុស្សពេញវ័យ") : t("adults", "មនុស្សពេញវ័យ");
    const childLabel =
      children === 1 ? t("child", "កុមារ") : t("children", "កុមារ");
    return `${number(adults)} ${adultLabel} · ${number(children)} ${childLabel}`;
  }

  function cell(row: BookingTransactionRow, key: ColumnKey) {
    if (key === "arrivalDate")
      return formatBusinessDate(row.arrivalDate) + " " + row.arrivalTime;
    if (key === "status") return status(row.status);
    if (key === "guestName") return row.guestName || "—";
    return row[key];
  }
  const rows = computed(() => {
    const key = sortBy.value;
    const direction = sortDir.value === "asc" ? 1 : -1;
    const collator = new Intl.Collator(locale.value);
    function compare(a: BookingTransactionRow, b: BookingTransactionRow) {
      if (key === "pax") return a.pax - b.pax;
      if (key === "arrivalDate")
        return (
          a.arrivalDate.localeCompare(b.arrivalDate) ||
          a.arrivalTime.localeCompare(b.arrivalTime)
        );
      return collator.compare(String(cell(a, key)), String(cell(b, key)));
    }
    return [...w.reportRows.value].sort(
      (a, b) => direction * compare(a, b) || a.id.localeCompare(b.id),
    );
  });
  const totals = computed(() => {
    const byStatus = {
      requested: 0,
      confirmed: 0,
      checked_in: 0,
      checked_out: 0,
      no_show: 0,
      cancelled: 0,
      declined: 0,
    };
    const days = new Set<string>();
    let guests = 0,
      adults = 0,
      children = 0;
    for (const row of w.reportRows.value) {
      guests += row.pax;
      adults += row.adults;
      children += row.children;
      days.add(row.arrivalDate);
      byStatus[row.status]++;
    }
    return {
      bookings: w.reportRows.value.length,
      guests,
      adults,
      children,
      days: days.size,
      byStatus,
    };
  });
  const metrics = computed(() => {
    const { bookings, guests, days, byStatus } = totals.value;
    return [
      {
        key: "bookings",
        label: t("Bookings", "ការកក់"),
        value: number(bookings),
        accent: "blue",
        icon: "lucide-calendar-check",
        description: t("Bookings in this period", "ការកក់ក្នុងរយៈពេលនេះ"),
      },
      {
        key: "guests",
        label: t("Guests", "ភ្ញៀវ"),
        value: number(guests),
        accent: "teal",
        icon: "lucide-users",
        description: t("Total booked guests", "ចំនួនភ្ញៀវសរុបដែលបានកក់"),
      },
      {
        key: "average",
        label: t("Average party size", "ចំនួនភ្ញៀវជាមធ្យម"),
        value: number(bookings ? guests / bookings : 0),
        accent: "violet",
        icon: "lucide-users-round",
        description: t("Guests per booking", "ភ្ញៀវក្នុងមួយការកក់"),
      },
      {
        key: "days",
        label: t("Arrival days", "ថ្ងៃមកដល់"),
        value: number(days),
        accent: "blue",
        icon: "lucide-calendar-days",
        description: t("Days with bookings", "ថ្ងៃដែលមានការកក់"),
      },
      {
        key: "requested",
        label: status("requested"),
        value: number(byStatus.requested),
        accent: "blue",
        icon: "lucide-clock",
        description: t("Awaiting confirmation", "កំពុងរង់ចាំការបញ្ជាក់"),
      },
      {
        key: "confirmed",
        label: status("confirmed"),
        value: number(byStatus.confirmed),
        accent: "teal",
        icon: "lucide-circle-check",
        description: "",
      },
      {
        key: "checked_in",
        label: t("Check-ins", "បានចូលអង្គុយ"),
        value: number(byStatus.checked_in + byStatus.checked_out),
        accent: "violet",
        icon: "lucide-log-in",
        description: t(
          "Includes checked-out bookings",
          "រួមទាំងការកក់ដែលបានចាកចេញ",
        ),
      },
      {
        key: "checked_out",
        label: status("checked_out"),
        value: number(byStatus.checked_out),
        accent: "teal",
        icon: "lucide-log-out",
        description: "",
      },
      {
        key: "no_show",
        label: t("No-shows", "មិនបានមក"),
        value: number(byStatus.no_show),
        accent: "amber",
        icon: "lucide-user-minus",
        description: "",
      },
      {
        key: "cancelled",
        label: status("cancelled"),
        value: number(byStatus.cancelled),
        accent: "red",
        icon: "lucide-ban",
        description: "",
      },
      {
        key: "declined",
        label: status("declined"),
        value: number(byStatus.declined),
        accent: "red",
        icon: "lucide-circle-x",
        description: "",
      },
    ];
  });
  const pages = computed(() =>
    Math.max(1, Math.ceil(rows.value.length / pageSize.value)),
  );
  const pagedRows = computed(() =>
    rows.value.slice(
      (page.value - 1) * pageSize.value,
      page.value * pageSize.value,
    ),
  );
  watch([sortBy, sortDir, pageSize], () => {
    page.value = 1;
  });
  watch(pages, (value) => {
    page.value = Math.min(page.value, value);
  });
  watch(w.reportRows, () => {
    page.value = 1;
  });
  watch(w.busy, (value) => {
    if (!value && !w.error.value)
      updatedAt.value = formatSaleTimestamp(
        new Date().toISOString(),
        w.timezone.value,
      );
  });
  function sort(key: typeof sortBy.value) {
    if (sortBy.value === key)
      sortDir.value = sortDir.value === "asc" ? "desc" : "asc";
    else {
      sortBy.value = key;
      sortDir.value = key === "pax" ? "desc" : "asc";
    }
  }
  const appliedFrom = computed(() => w.filters.from || w.today.value),
    appliedTo = computed(() => w.filters.to || w.today.value);
  const dateScope = computed(
    () =>
      formatBusinessDate(appliedFrom.value) +
      " — " +
      formatBusinessDate(appliedTo.value),
  );
  const draft = reactive({ from: "", to: "", branchId: "" });
  function resetDraft() {
    Object.assign(draft, {
      from: appliedFrom.value,
      to: appliedTo.value,
      branchId:
        w.branches.value.length === 1
          ? w.branches.value[0].id
          : w.filters.branchId,
    });
  }
  watch(
    [
      appliedFrom,
      appliedTo,
      () => w.filters.branchId,
      () => w.branches.value.map((b) => b.id).join(","),
    ],
    resetDraft,
    { immediate: true },
  );
  const validation = computed(() =>
    !validBookingDate(draft.from) || !validBookingDate(draft.to)
      ? t("Select a valid date range.", "សូមជ្រើសរើសរយៈពេលដែលត្រឹមត្រូវ។")
      : draft.from > draft.to
        ? t(
            "From date must be on or before To date.",
            "ថ្ងៃចាប់ផ្តើមត្រូវនៅមុន ឬត្រូវនឹងថ្ងៃបញ្ចប់។",
          )
        : "",
  );
  function apply() {
    if (validation.value || w.busy.value) return;
    Object.assign(w.filters, {
      from: draft.from,
      to: draft.to,
      branchId:
        w.branches.value.length === 1 ? w.branches.value[0].id : draft.branchId,
    });
    page.value = 1;
  }
  function preset(value: "today" | "week" | "month") {
    draft.to = w.today.value;
    draft.from =
      value === "week"
        ? addBookingDays(w.today.value, -6)
        : value === "month"
          ? w.today.value.slice(0, 7) + "-01"
          : w.today.value;
    apply();
  }
  function reset() {
    Object.assign(draft, {
      from: w.today.value,
      to: w.today.value,
      branchId: w.branches.value.length === 1 ? w.branches.value[0].id : "",
    });
    apply();
  }
  function outputData() {
    const exportColumns = columns.value.flatMap(({ key, label, numeric }) => {
      const column = { key, label, numeric };
      if (key === "guestName")
        return [
          column,
          {
            key: "guestPhone",
            label: t("Phone number", "លេខទូរសព្ទ"),
            numeric: false,
          },
        ];
      if (key === "pax")
        return [
          column,
          { key: "adults", label: t("Adults", "មនុស្សពេញវ័យ"), numeric: true },
          { key: "children", label: t("Children", "កុមារ"), numeric: true },
        ];
      return [column];
    });
    const { guests, adults, children } = totals.value;
    return {
      title: reportTitle.value,
      group: title.value,
      period: dateScope.value,
      branch:
        w.branches.value.find(
          (b) =>
            b.id ===
            (w.branches.value.length === 1
              ? w.branches.value[0].id
              : w.filters.branchId),
        )?.name || t("All branches", "គ្រប់សាខា"),
      columns: exportColumns,
      rows: rows.value.map((row) => ({
        ...Object.fromEntries(
          columns.value.map(({ key }) => [key, cell(row, key)]),
        ),
        guestPhone: row.guestPhone,
        adults: row.adults,
        children: row.children,
      })),
      totals: { id: t("Total", "សរុប"), pax: guests, adults, children },
      kpis: metrics.value.map((m) => ({ label: m.label, value: m.value })),
      locale: locale.value,
      business: store.business.slug || store.business.name,
      printed: formatSaleTimestamp(new Date().toISOString(), w.timezone.value),
      empty: t("No bookings in this period.", "គ្មានការកក់នៅក្នុងរយៈពេលនេះទេ។"),
    };
  }
  async function download(format: "csv" | "xlsx") {
    if (exporting.value || w.busy.value || w.error.value) return;
    exporting.value = true;
    outputError.value = "";
    try {
      const blob = await bookingReportExport(format, outputData());
      if (controller.signal.aborted) return;
      const url = URL.createObjectURL(blob),
        a = document.createElement("a");
      a.href = url;
      a.download = `booking-transactions-${appliedFrom.value}-${appliedTo.value}.${format}`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch {
      outputError.value = t(
        "Could not export the report. Please try again.",
        "មិនអាចនាំចេញរបាយការណ៍បានទេ។ សូមព្យាយាមម្ដងទៀត។",
      );
    } finally {
      exporting.value = false;
    }
  }
  async function print() {
    if (printing.value || w.busy.value || w.error.value) return;
    printing.value = true;
    outputError.value = "";
    try {
      const { printSaleSummaryDocument } =
        await import("../reports/sale_reports/services/printSaleSummaryDocument");
      if (controller.signal.aborted) return;
      await printSaleSummaryDocument(
        bookingReportPrintHtml(outputData()),
        reportTitle.value,
        controller.signal,
      );
    } catch {
      if (!controller.signal.aborted)
        outputError.value = t(
          "Could not print the report. Please try again.",
          "មិនអាចបោះពុម្ពរបាយការណ៍បានទេ។ សូមព្យាយាមម្ដងទៀត។",
        );
    } finally {
      printing.value = false;
    }
  }
  return {
    t,
    reportTitle,
    title,
    columns,
    cell,
    status,
    bookingRoute: w.bookingRoute,
    rows,
    pagedRows,
    totals,
    metrics,
    number,
    partyBreakdown,
    page,
    pages,
    pageSize,
    sortBy,
    sortDir,
    sort,
    draft,
    validation,
    resetDraft,
    apply,
    preset,
    reset,
    dateScope,
    updatedAt,
    expanded,
    exporting,
    printing,
    outputError,
    outputData,
    download,
    print,
  };
}
export type BookingReportState = ReturnType<typeof useBookingReports>;
