import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import type { CashierShiftOverview } from "../../../../../../shared/cashierShiftOverview";
import type {
  OperationCurrency,
  OperationOptions,
  OperationsPage,
} from "../../../../../../shared/posOperations";
import { useAdminStore } from "../../../stores/admin";
import { formatPosAmount } from "../../../utils/currency";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import { saleReferenceLabel } from "../../../utils/saleReference";
import { useOperationSummaryPrint } from "../../operations/composables/useOperationSummaryPrint";
import { useOverviewPrint } from "./useOverviewPrint";
import { shiftOverviewPrintDocument } from "../utils/overviewPrintDocument";
import { useCashierShiftOverviewExport } from "./useCashierShiftOverviewExport";

const endpoint = "/api/admin/pos/cashier-shift-overview";
export function useCashierShiftOverview() {
  const { t, locale } = useI18n();
  const store = useAdminStore();
  const branch = ref(""),
    profile = ref(""),
    status = ref("open"),
    selected = ref("");
  const options = ref<OperationOptions>({ branches: [], profiles: [] });
  const list = ref<OperationsPage>();
  const report = ref<CashierShiftOverview>();
  const loading = ref(false),
    listLoading = ref(false),
    error = ref(""),
    optionsError = ref("");
  const {
    reportOpen,
    reportLoading,
    reportError,
    previewHtml,
    openReport,
    closeReport,
    reportType,
    reportTypeOptions,
    paper,
    paperOptions,
    printing,
    reportTitle,
    loadReport,
    printReport,
    sectionOptions,
    toggleSection,
  } = useOperationSummaryPrint(undefined, {
    basePath: endpoint,
    contextKey: () =>
      JSON.stringify([
        branch.value,
        profile.value,
        status.value,
        selected.value,
      ]),
  });
  const selectedDayId = ref(""),
    selectedShiftId = ref("");
  const canViewDays = computed(() => store.canAccessPage("workingDays")),
    canViewShifts = computed(() => store.canAccessPage("cashierShifts"));
  let detailTrigger: HTMLElement | undefined;
  function openDay(id: string) {
    if (!canViewDays.value || !id) return;
    if (
      !selectedDayId.value &&
      !selectedShiftId.value &&
      document.activeElement instanceof HTMLElement
    )
      detailTrigger = document.activeElement;
    selectedShiftId.value = "";
    selectedDayId.value = id;
  }
  function openShift(id: string) {
    if (!canViewShifts.value || !id) return;
    if (
      !selectedDayId.value &&
      !selectedShiftId.value &&
      document.activeElement instanceof HTMLElement
    )
      detailTrigger = document.activeElement;
    selectedDayId.value = "";
    selectedShiftId.value = id;
  }
  async function closeRelatedDetail() {
    selectedDayId.value = "";
    selectedShiftId.value = "";
    await nextTick();
    if (detailTrigger?.isConnected) detailTrigger.focus();
    detailTrigger = undefined;
  }
  let optionsRequest: AbortController | undefined,
    listRequest: AbortController | undefined,
    detailRequest: AbortController | undefined;
  let timer: ReturnType<typeof setInterval> | undefined;
  const branchOptions = computed(() => [
    { label: t("salesDashboard.allBranches"), value: "" },
    ...options.value.branches.map((row) => ({
      label: row.name,
      value: row.id,
    })),
  ]);
  const profileOptions = computed(() => [
    { label: t("salesDashboard.allRegisters"), value: "" },
    ...options.value.profiles
      .filter((row) => !branch.value || row.branch_id === branch.value)
      .map((row) => ({ label: row.name, value: row.id })),
  ]);
  const statusOptions = computed(() => [
    { label: t("shiftOverview.current"), value: "open" },
    { label: t("shiftOverview.closed"), value: "closed" },
    { label: t("shiftOverview.all"), value: "" },
  ]);
  const shiftOptions = computed(() =>
    (list.value?.records || []).map((row) => ({
      value: row.id,
      label: [
        row.profile_name,
        saleReferenceLabel(row),
        formatBusinessDate(row.business_date),
      ]
        .filter(Boolean)
        .join(" · "),
    })),
  );
  const record = computed(() => report.value?.record);
  const day = computed(() => report.value?.working_day);
  const busy = computed(() => loading.value || listLoading.value);
  const money = (
    value: number | null | undefined,
    currency: OperationCurrency = record.value?.base_currency || "USD",
  ) =>
    value == null
      ? t("shiftOverview.unavailable")
      : formatPosAmount(value, currency);
  const time = (value?: string | null) =>
    value
      ? formatSaleTimestamp(
          value,
          record.value?.timezone || store.business.timezone,
        )
      : "—";
  const metrics = computed(() =>
    report.value
      ? [
          {
            label: t("salesDashboard.salesRevenue"),
            value: money(report.value.totals.revenue),
            color: "bg-teal-50 text-teal-900 border-teal-200",
          },
          {
            label: t("operations.paidBills"),
            value: String(report.value.totals.paid_bills),
            color: "bg-blue-50 text-blue-900 border-blue-200",
          },
          {
            label: t("operations.report.averagePaidBill"),
            value: money(report.value.totals.average),
            color: "bg-violet-50 text-violet-900 border-violet-200",
          },
          {
            label: t("salesDashboard.refunds"),
            value: money(report.value.totals.refunds),
            color: "bg-rose-50 text-rose-900 border-rose-200",
          },
        ]
      : [],
  );
  const breakdown = computed(() =>
    report.value
      ? [
          {
            label: t("shiftOverview.beforeVoids"),
            value: report.value.totals.billed,
          },
          {
            label: t("salesDashboard.refunds"),
            value: report.value.totals.refunds,
          },
          {
            label: t("shiftOverview.netDiscounts"),
            value: report.value.totals.discounts,
          },
          {
            label: t("salesDashboard.totalVat"),
            value: report.value.totals.tax,
          },
          { label: t("salesDashboard.tips"), value: report.value.totals.tips },
          {
            label: t("salesDashboard.currencyRounding"),
            value: report.value.totals.rounding,
          },
        ]
      : [],
  );
  const drawers = computed(() =>
    (["USD", "KHR"] as const).flatMap((currency) => {
      const rows =
        report.value?.drawers.filter((row) => row.currency === currency) || [];
      if (!rows.length) return [];
      const sum = (
        key:
          | "opening_minor"
          | "sales_minor"
          | "cash_in_minor"
          | "cash_out_minor"
          | "expected_minor",
      ) => rows.reduce((total, row) => total + (row[key] || 0), 0);
      return [
        {
          currency,
          rows,
          opening: sum("opening_minor"),
          sales: sum("sales_minor"),
          cashIn: sum("cash_in_minor"),
          cashOut: sum("cash_out_minor"),
          expected: sum("expected_minor"),
        },
      ];
    }),
  );
  const payments = computed(() =>
    (["USD", "KHR"] as const).flatMap((currency) => {
      const rows =
        report.value?.payments.filter((row) => row.currency === currency) || [];
      return rows.length
        ? [
            {
              currency,
              rows,
              total: rows.reduce((sum, row) => sum + row.amount_minor, 0),
            },
          ]
        : [];
    }),
  );
  const { exporting, exportError, exportActions, retryExport } =
    useCashierShiftOverviewExport({
      report,
      available: () => Boolean(report.value && !busy.value && !error.value),
      contextKey: () =>
        JSON.stringify([
          branch.value,
          profile.value,
          status.value,
          selected.value,
        ]),
      filters: () =>
        [
          {
            label: t("salesDashboard.branch"),
            value: branch.value,
            options: branchOptions.value,
          },
          {
            label: t("salesDashboard.register"),
            value: profile.value,
            options: profileOptions.value,
          },
          {
            label: t("shiftOverview.status"),
            value: status.value,
            options: statusOptions.value,
          },
        ].flatMap((filter) =>
          filter.value
            ? [
                {
                  label: filter.label,
                  value:
                    filter.options.find(
                      (option) => option.value === filter.value,
                    )?.label || filter.value,
                },
              ]
            : [],
        ),
    });
  async function loadOptions() {
    optionsRequest?.abort();
    optionsError.value = "";
    const controller = new AbortController();
    optionsRequest = controller;
    try {
      const result: OperationOptions = await store.request(
        endpoint + "/options",
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) options.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        optionsError.value =
          cause instanceof Error ? cause.message : t("selling.loadFailed");
    }
  }
  async function loadDetail(keepPrevious = false) {
    detailRequest?.abort();
    closeReport();
    error.value = "";
    if (!keepPrevious) report.value = undefined;
    if (!selected.value) {
      loading.value = false;
      return;
    }
    const controller = new AbortController();
    detailRequest = controller;
    loading.value = true;
    try {
      const result: CashierShiftOverview = await store.request(
        endpoint + "/shifts/" + encodeURIComponent(selected.value),
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) report.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("selling.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  async function loadList(page = 1, keepPrevious = false) {
    listRequest?.abort();
    detailRequest?.abort();
    loading.value = false;
    if (!keepPrevious) {
      report.value = undefined;
      list.value = undefined;
      closeReport();
    }
    error.value = "";
    listLoading.value = true;
    const controller = new AbortController();
    listRequest = controller;
    const query = new URLSearchParams({ page: String(page), page_size: "50" });
    if (branch.value) query.set("branch_id", branch.value);
    if (profile.value) query.set("profile_id", profile.value);
    if (status.value) query.set("status", status.value);
    try {
      const result: OperationsPage = await store.request(
        endpoint + "/shifts?" + query,
        { signal: controller.signal },
      );
      if (controller.signal.aborted) return;
      list.value = result;
      const next = result.records.some((row) => row.id === selected.value)
        ? selected.value
        : result.records[0]?.id || "";
      if (next !== selected.value) selected.value = next;
      else await loadDetail(keepPrevious);
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("selling.loadFailed");
    } finally {
      if (!controller.signal.aborted) listLoading.value = false;
    }
  }
  const print = useOverviewPrint({
    triggerId: "shift-overview-print-button",
    available: () => Boolean(report.value && !busy.value && !error.value),
    contextKey: () =>
      JSON.stringify([
        branch.value,
        profile.value,
        status.value,
        selected.value,
      ]),
    timezone: () =>
      record.value?.timezone || store.business.timezone || "Asia/Phnom_Penh",
    sections: () => [
      { key: "header", label: t("overviewPrint.header") },
      { key: "filters", label: t("overviewPrint.filters") },
      { key: "context", label: t("overviewPrint.context") },
      ...(["performance", "drawer", "activity", "payments"] as const).map(
        (key) => ({ key, label: t("shiftOverview." + key) }),
      ),
      { key: "breakdown", label: t("operations.report.saleBreakdown") },
      { key: "footer", label: t("overviewPrint.footer") },
    ],
    defaults: () =>
      Object.fromEntries(
        [
          "header",
          "filters",
          "context",
          "performance",
          "drawer",
          "activity",
          "breakdown",
          "payments",
          "footer",
        ].map((key) => [key, true]),
      ),
    build(selection, _signal, context) {
      if (!report.value) throw Error(t("selling.loadFailed"));
      const data = JSON.parse(
        JSON.stringify(report.value),
      ) as CashierShiftOverview;
      return shiftOverviewPrintDocument(
        data,
        {
          metrics: metrics.value.map((m) => ({
            label: m.label,
            value: m.value,
          })),
          breakdown: breakdown.value.map((r) => ({
            label: r.label,
            value: money(r.value),
          })),
          drawers: JSON.parse(JSON.stringify(drawers.value)),
          payments: JSON.parse(JSON.stringify(payments.value)),
          branch: branch.value,
          profile: profile.value,
          status: status.value,
        },
        selection,
        context,
      );
    },
  });
  function refresh() {
    if (optionsError.value) void loadOptions();
    void loadList(list.value?.page || 1, true);
  }
  function refreshVisible() {
    if (
      !document.hidden &&
      !busy.value &&
      !reportOpen.value &&
      !selectedDayId.value &&
      !selectedShiftId.value
    )
      refresh();
  }
  watch(branch, () => {
    profile.value = "";
  });
  watch([branch, profile, status], () => {
    void loadList();
  });
  watch(selected, () => {
    void closeRelatedDetail();
    void loadDetail();
  });
  watch(
    [() => store.business.id, () => store.user.id],
    () => void closeRelatedDetail(),
  );
  onMounted(() => {
    void loadOptions();
    void loadList();
    timer = setInterval(refreshVisible, 60000);
    document.addEventListener("visibilitychange", refreshVisible);
  });
  onBeforeUnmount(() => {
    optionsRequest?.abort();
    listRequest?.abort();
    detailRequest?.abort();
    clearInterval(timer);
    document.removeEventListener("visibilitychange", refreshVisible);
  });
  return {
    t,
    print,
    exporting,
    exportError,
    exportActions,
    retryExport,
    branch,
    profile,
    status,
    selected,
    branchOptions,
    profileOptions,
    statusOptions,
    shiftOptions,
    record,
    day,
    report,
    list,
    busy,
    loading,
    error,
    optionsError,
    metrics,
    breakdown,
    drawers,
    payments,
    money,
    time,
    reference: saleReferenceLabel,
    date: formatBusinessDate,
    loadList,
    refresh,
    reportOpen,
    reportLoading,
    reportError,
    previewHtml,
    openReport,
    closeReport,
    reportType,
    reportTypeOptions,
    paper,
    paperOptions,
    printing,
    reportTitle,
    loadReport,
    printReport,
    sectionOptions,
    toggleSection,
    selectedDayId,
    selectedShiftId,
    canViewDays,
    canViewShifts,
    openDay,
    openShift,
    closeRelatedDetail,
  };
}
