import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import { useDefaultBranchFilter } from "../../../composables/useDefaultBranchFilter";
import { formatPosAmount } from "../../../utils/currency";
import {
  formatBusinessDate,
  formatSaleTimestamp,
  parseSaleTimestamp,
} from "../../../utils/salesTable";
import { saleReferenceLabel } from "../../../utils/saleReference";
import type {
  AdminTablePlan,
  TablePlanTable,
  TablePlanBill,
  TablePlanStatus,
} from "../../../../../../shared/adminTablePlan";
import { placementStyle, tableAmounts, tablePlanSections } from "../tablePlan";

export function useTablePlan() {
  const { t } = useI18n(),
    store = useAdminStore();
  const report = ref<AdminTablePlan | null>(null),
    loading = ref(false),
    error = ref("");
  const branchId = useDefaultBranchFilter(),
    groupId = ref(""),
    search = ref(""),
    status = ref(""),
    view = ref("grid");
  const selectedSaleId = ref(""),
    selectedTableId = ref(""),
    billsOpen = ref(false);
  const images = ref<Record<string, string>>({}),
    imageErrors = ref<Record<string, boolean>>({});
  const imageCache = new Map<string, { url: string; groupId: string }>();
  let request: AbortController | undefined,
    imageRequest: AbortController | undefined,
    timer = 0;
  const preferenceKey = computed(
    () => "admin-table-plan-view:" + store.business.id + ":" + store.user.id,
  );
  function readView() {
    try {
      view.value =
        localStorage.getItem(preferenceKey.value) === "layout"
          ? "layout"
          : "grid";
    } catch {
      view.value = "grid";
    }
  }
  readView();
  watch(preferenceKey, readView);
  watch(view, (value) => {
    try {
      localStorage.setItem(preferenceKey.value, value);
    } catch {
      /* Optional preference. */
    }
  });
  const sections = computed(() =>
    tablePlanSections(report.value, search.value, status.value, groupId.value),
  );
  const selectedTable = computed(() =>
    report.value?.tables.find((table) => table.id === selectedTableId.value),
  );
  const showBranchFilter = computed(
    () => (report.value?.branches.length ?? 0) > 1,
  );
  const branchOptions = computed(() => [
    { value: "", label: t("salesDashboard.allBranches") },
    ...(report.value?.branches || []).map((branch) => ({
      value: branch.id,
      label: branch.name,
    })),
  ]);
  const groupTabs = computed(() => [
    { id: "", label: t("pages.tables.allGroups") },
    ...(report.value?.groups || []).map((group) => ({
      id: group.id,
      label: group.name,
    })),
  ]);
  const visibleTableCount = computed(() =>
    sections.value.reduce((count, group) => count + group.tables.length, 0),
  );
  const occupancyPercent = computed(() => {
    const summary = report.value?.summary;
    return summary?.tables ? (summary.occupied / summary.tables) * 100 : 0;
  });
  function money(amount: number, currency: "USD" | "KHR") {
    return formatPosAmount(amount, currency);
  }
  const kpis = computed(() => {
    const summary = report.value?.summary;
    if (!summary) return [];
    const display = (amounts: typeof summary.outstanding) =>
      amounts.length
        ? amounts.map((amount) => money(amount.amount_minor, amount.currency))
        : [money(0, store.business.currency)];
    return [
      {
        key: "occupied" as const,
        label: t("tablePlan.occupied"),
        values: [summary.occupied + " / " + summary.tables],
        detail: summary.bill_requested
          ? t("tablePlan.awaitingBill", { count: summary.bill_requested })
          : "",
        help: "",
      },
      {
        key: "available" as const,
        label: t("tablePlan.available"),
        values: [String(summary.available)],
        detail: summary.booked
          ? t("tablePlan.bookedCount", { count: summary.booked })
          : "",
        help: "",
      },
      {
        key: "openBills" as const,
        label: t("tablePlan.currentBills"),
        values: [String(summary.open_bills)],
        detail: "",
        help: t("tablePlan.liveHelp"),
      },
      {
        key: "outstanding" as const,
        label: t("tablePlan.outstanding"),
        values: display(summary.outstanding),
        detail: "",
        help: t("tablePlan.liveHelp"),
      },
      {
        key: "served" as const,
        label: t("tablePlan.servedToday"),
        values: [String(summary.served_count)],
        detail: "",
        help: t("tablePlan.servedHelp"),
      },
      {
        key: "netSales" as const,
        label: t("tablePlan.netSales"),
        values: display(summary.net_sales),
        detail: "",
        help: t("tablePlan.netSalesHelp"),
      },
    ];
  });
  const legend = computed(() => {
    const summary = report.value?.summary;
    return (["available", "occupied", "bill_requested", "booked"] as const).map(
      (status) => ({
        status,
        label: t("tablePlan.statuses." + status),
        // The occupied filter includes tables that have requested their bill.
        count: summary?.[status] ?? 0,
      }),
    );
  });
  function tableItems(table: TablePlanTable) {
    return table.sales.reduce((sum, sale) => sum + sale.item_quantity, 0);
  }

  function tableTotal(table: TablePlanTable) {
    const amounts = tableAmounts(table);
    return amounts
      .map((amount) => money(amount.amount_minor, amount.currency))
      .join(" · ");
  }
  function time(value: string | null) {
    return (
      formatSaleTimestamp(
        value,
        report.value?.timezone || store.business.timezone,
      ) || "—"
    );
  }
  function since(table: TablePlanTable) {
    const oldest = table.sales
      .map((sale) => parseSaleTimestamp(sale.created_at)?.getTime())
      .filter((value): value is number => value != null);
    if (!oldest.length) return "";
    const minutes = Math.max(
      0,
      Math.floor(
        (Date.parse(report.value?.updated_at || "") - Math.min(...oldest)) /
          60000,
      ),
    );
    return minutes < 60
      ? t("tablePlan.minutes", { count: minutes })
      : t("tablePlan.hoursMinutes", {
          hours: Math.floor(minutes / 60),
          minutes: minutes % 60,
        });
  }
  function tableReference(table: TablePlanTable) {
    return table.sales[0] ? saleReferenceLabel(table.sales[0]) : "";
  }
  function tableName(table: TablePlanTable) {
    return table.label || table.code;
  }
  function tableAria(table: TablePlanTable) {
    return [
      tableName(table),
      t("tablePlan.statuses." + table.status),
      t("tablePlan.billCount", { count: table.sales.length }),
      tableTotal(table),
      table.booking_arrival_at
        ? t("tablePlan.reservation") + " · " + time(table.booking_arrival_at)
        : "",
      table.booking_pax
        ? t("tablePlan.guests", { count: table.booking_pax })
        : "",
      t("tablePlan.servedCount", { count: table.served_count }),
    ]
      .filter(Boolean)
      .join(" · ");
  }
  function theme(
    value: TablePlanStatus,
  ): "green" | "blue" | "amber" | "violet" {
    return value === "available"
      ? "green"
      : value === "bill_requested"
        ? "amber"
        : value === "booked"
          ? "violet"
          : "blue";
  }
  function openTable(table: TablePlanTable) {
    if (!table.sales.length) return;
    selectedTableId.value = table.id;
    if (table.sales.length === 1) selectedSaleId.value = table.sales[0].id;
    else billsOpen.value = true;
  }
  function openBill(bill: TablePlanBill) {
    billsOpen.value = false;
    selectedSaleId.value = bill.id;
  }
  function resetSelection() {
    selectedTableId.value = "";
    selectedSaleId.value = "";
    billsOpen.value = false;
  }
  async function load() {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    const query = new URLSearchParams();
    if (branchId.value) query.set("branch_id", branchId.value);
    if (groupId.value) query.set("group_id", groupId.value);
    try {
      const result: AdminTablePlan = await store.request(
        "/api/admin/pos/table-plan?" + query,
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) report.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("tablePlan.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  function resetFilters() {
    search.value = "";
    status.value = "";
    if (branchId.value) branchId.value = "";
    else if (groupId.value) groupId.value = "";
    else void load();
  }
  function filterChanged(clearReport = true) {
    resetSelection();
    if (clearReport) report.value = null;
    void load();
  }
  watch(branchId, () => {
    report.value = null;
    if (groupId.value) groupId.value = "";
    else filterChanged();
  });
  // Keep the tab row mounted while switching groups, including keyboard focus.
  watch(groupId, () => filterChanged(false));
  async function loadImages() {
    imageRequest?.abort();
    const controller = new AbortController();
    imageRequest = controller;
    if (view.value !== "layout") return;
    const needed = sections.value.filter(
      (group) =>
        group.layout?.canvas.image?.id &&
        /^[0-9a-f]{64}$/.test(group.layout.canvas.image.id),
    );
    const keys = new Set(
      needed.map((group) => group.id + ":" + group.layout!.canvas.image!.id),
    );
    for (const [key, cached] of imageCache)
      if (!keys.has(key)) {
        URL.revokeObjectURL(cached.url);
        imageCache.delete(key);
      }
    images.value = Object.fromEntries(
      [...imageCache.values()].map((cached) => [cached.groupId, cached.url]),
    );
    imageErrors.value = {};
    await Promise.allSettled(
      needed.map(async (group) => {
        const imageId = group.layout!.canvas.image!.id,
          key = group.id + ":" + imageId;
        if (imageCache.has(key)) return;
        try {
          const blob: Blob = await store.request(
            "/api/admin/pos/table-plan/groups/" +
              encodeURIComponent(group.id) +
              "/images/" +
              imageId,
            { signal: controller.signal },
            "blob",
          );
          if (controller.signal.aborted) return;
          const url = URL.createObjectURL(blob);
          imageCache.set(key, { url, groupId: group.id });
          images.value = { ...images.value, [group.id]: url };
        } catch {
          if (!controller.signal.aborted)
            imageErrors.value = { ...imageErrors.value, [group.id]: true };
        }
      }),
    );
  }
  watch([sections, view], () => void loadImages());
  onMounted(() => {
    void load();
    timer = window.setInterval(() => {
      if (!document.hidden && !loading.value) void load();
    }, 30000);
  });
  onBeforeUnmount(() => {
    request?.abort();
    imageRequest?.abort();
    window.clearInterval(timer);
    for (const cached of imageCache.values()) URL.revokeObjectURL(cached.url);
  });
  return {
    t,
    report,
    loading,
    error,
    branchId,
    groupId,
    search,
    status,
    view,
    sections,
    kpis,
    legend,
    visibleTableCount,
    occupancyPercent,
    showBranchFilter,
    branchOptions,
    groupTabs,
    selectedSaleId,
    selectedTable,
    billsOpen,
    images,
    imageErrors,
    load,
    resetFilters,
    money,
    tableTotal,
    tableItems,
    time,
    since,
    tableName,
    tableReference,
    tableAria,
    theme,
    openTable,
    openBill,
    placementStyle,
    saleReferenceLabel,
    formatBusinessDate,
  };
}
