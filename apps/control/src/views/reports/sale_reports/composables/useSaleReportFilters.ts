import {
  computed,
  onBeforeUnmount,
  onMounted,
  reactive,
  ref,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../../stores/admin";
import {
  SALE_SUMMARY_MAX_DAYS,
  type SaleSummaryFilters,
  type SaleSummaryOptions,
} from "../../../../../../../shared/saleSummaryReport";
import { formatBusinessDate } from "../../../../utils/salesTable";
import { formatSaleSummaryDatedName } from "../services/saleSummaryFormatting";
export function useSaleReportFilters(
  fetchOptions: (signal: AbortSignal) => Promise<SaleSummaryOptions>,
  onApply: () => void,
  onOptions?: () => void,
  currentFilters?: () => SaleSummaryFilters | undefined,
) {
  const { t } = useI18n();
  const store = useAdminStore();
  const advancedOpen = ref(false),
    validation = ref(""),
    optionsError = ref("");
  let optionsRequest: AbortController | undefined;
  const api = { options: fetchOptions };
  function today() {
    const parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: store.business.timezone || "Asia/Phnom_Penh",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).formatToParts(new Date());
    return ["year", "month", "day"]
      .map((key) => parts.find((p) => p.type === key)!.value)
      .join("-");
  }
  const defaults = (): SaleSummaryFilters => ({
    from: today().slice(0, 8) + "01",
    to: today(),
    branch_id: store.defaultBranchId,
    profile_id: "",
    customer_id: "",
    table_id: "",
    table_group_id: "",
    sale_type: "",
    payment_type_id: "",
    revenue_group: "",
    working_day_id: "",
    shift_id: "",
    reversals: "include",
  });
  const draft = reactive(defaults());
  const mobileQuery = window.matchMedia("(max-width: 767px)");
  const mobileFilters = ref(mobileQuery.matches);
  const filterSheetOpen = ref(false);
  function updateMobileFilters() {
    mobileFilters.value = mobileQuery.matches;
    if (!mobileFilters.value) filterSheetOpen.value = false;
  }
  function restoreFilterFocus() {
    if (advancedOpen.value) return;
    document.getElementById("sale-summary-filter-trigger")?.focus();
  }
  function openAdvancedSearch() {
    filterSheetOpen.value = false;
    advancedOpen.value = true;
  }
  function restoreAdvancedFocus() {
    document
      .getElementById(
        mobileFilters.value
          ? "sale-summary-filter-trigger"
          : "summary-advanced-trigger",
      )
      ?.focus();
  }
  const applied = ref(defaults());
  watch(() => store.defaultBranchId, value => {
    draft.branch_id = value;
    draft.profile_id = draft.table_id = draft.table_group_id = draft.working_day_id = draft.shift_id = "";
    apply();
  });
  const options = ref<SaleSummaryOptions>({
    branches: [],
    profiles: [],
    customers: [],
    tables: [],
    table_groups: [],
    sale_types: [],
    payment_types: [],
    revenue_groups: [],
    working_days: [],
    cashier_shifts: [],
  });
  const dirty = computed(
    () => JSON.stringify(draft) !== JSON.stringify(applied.value),
  );
  const dateScope = computed(() =>
    t("saleSummary.scope", {
      from: formatBusinessDate(currentFilters?.()?.from || draft.from),
      to: formatBusinessDate(currentFilters?.()?.to || draft.to),
    }),
  );
  const hasTables = computed(() => options.value.tables.length > 0);
  const basicSelectFields = computed(() =>
    (["branch_id", "profile_id"] as const).filter(
      (key) => key !== "branch_id" || options.value.branches.length > 1,
    ),
  );
  const hasTableGroups = computed(() => options.value.table_groups.length > 0);
  const advancedSelectFields = computed(() =>
    (
      [
        "revenue_group",
        "sale_type",
        "table_group_id",
        "table_id",
        "payment_type_id",
        "reversals",
      ] as const
    ).filter(
      (key) =>
        (key !== "table_id" || hasTables.value) &&
        (key !== "table_group_id" || hasTableGroups.value),
    ),
  );
  const advancedCount = computed(
    () =>
      [
        "table_id",
        "table_group_id",
        "sale_type",
        "payment_type_id",
        "revenue_group",
        "working_day_id",
        "shift_id",
      ].filter((key) => draft[key as keyof SaleSummaryFilters]).length +
      Number(draft.reversals !== "include"),
  );
  const choices = computed(() => {
    const all = (rows: { id: string; name: string }[]) => [
      { label: t("saleSummary.all"), value: "" },
      ...rows.map((row) => ({ label: row.name, value: row.id })),
    ];
    return {
      branch_id: all(options.value.branches),
      profile_id: all(
        options.value.profiles.filter(
          (row) => !draft.branch_id || row.branch_id === draft.branch_id,
        ),
      ),
      customer_id: all(options.value.customers),
      table_id: all(
        options.value.tables.map((row) => ({
          id: row.id,
          name: [row.branch_name, row.label || row.code]
            .filter(Boolean)
            .join(" · "),
        })),
      ),
      table_group_id: all(
        options.value.table_groups.filter(
          (row) => !draft.branch_id || row.branch_id === draft.branch_id,
        ),
      ),
      sale_type: all(options.value.sale_types),
      payment_type_id: all(options.value.payment_types),
      revenue_group: all(options.value.revenue_groups),
      working_day_id: all(
        options.value.working_days
          .filter(
            (row) => !draft.branch_id || row.branch_id === draft.branch_id,
          )
          .map((row) => ({
            ...row,
            name: formatSaleSummaryDatedName(row.name),
          })),
      ),
      shift_id: all(
        options.value.cashier_shifts
          .filter(
            (row) =>
              (!draft.branch_id || row.branch_id === draft.branch_id) &&
              (!draft.profile_id || row.profile_id === draft.profile_id) &&
              (!draft.working_day_id ||
                row.working_day_id === draft.working_day_id),
          )
          .map((row) => ({
            ...row,
            name: formatSaleSummaryDatedName(row.name),
          })),
      ),
      reversals: ["include", "exclude", "only"].map((value) => ({
        value,
        label: t("saleSummary." + value),
      })),
    };
  });
  watch(
    () => draft.branch_id,
    () => {
      draft.profile_id = "";
      draft.table_id = "";
      draft.table_group_id = "";
      draft.working_day_id = "";
      draft.shift_id = "";
    },
  );
  watch([() => draft.profile_id, () => draft.working_day_id], () => {
    if (
      draft.shift_id &&
      !choices.value.shift_id.some((row) => row.value === draft.shift_id)
    )
      draft.shift_id = "";
  });
  function apply() {
    const validDate = (value: string) =>
      /^\d{4}-\d{2}-\d{2}$/.test(value) &&
      Number.isFinite(Date.parse(value)) &&
      new Date(value).toISOString().slice(0, 10) === value;
    const days = (Date.parse(draft.to) - Date.parse(draft.from)) / 86400000 + 1;
    if (
      !validDate(draft.from) ||
      !validDate(draft.to) ||
      days < 1 ||
      days > SALE_SUMMARY_MAX_DAYS
    ) {
      validation.value = t("saleSummary.invalidRange");
      return;
    }
    validation.value = "";
    applied.value = { ...draft };
    filterSheetOpen.value = false;
    advancedOpen.value = false;
    onApply();
  }
  function reset() {
    Object.assign(draft, defaults());
    apply();
  }
  function preset(value: "today" | "week" | "month") {
    draft.to = today();
    draft.from =
      value === "today"
        ? draft.to
        : value === "month"
          ? draft.to.slice(0, 8) + "01"
          : new Date(Date.parse(draft.to) - 6 * 86400000)
              .toISOString()
              .slice(0, 10);
  }
  async function loadOptions() {
    optionsRequest?.abort();
    const controller = new AbortController();
    optionsRequest = controller;
    optionsError.value = "";
    try {
      const result = await api.options(controller.signal);
      if (!controller.signal.aborted) {
        options.value = result;
        onOptions?.();
      }
    } catch (cause) {
      if (!controller.signal.aborted)
        optionsError.value =
          cause instanceof Error ? cause.message : t("saleSummary.loadFailed");
    }
  }

  onMounted(() => mobileQuery.addEventListener("change", updateMobileFilters));
  onBeforeUnmount(() => {
    mobileQuery.removeEventListener("change", updateMobileFilters);
    optionsRequest?.abort();
  });
  return {
    draft,
    applied,
    options,
    choices,
    dirty,
    dateScope,
    hasTables,
    hasTableGroups,
    basicSelectFields,
    advancedSelectFields,
    advancedCount,
    mobileFilters,
    filterSheetOpen,
    restoreFilterFocus,
    openAdvancedSearch,
    restoreAdvancedFocus,
    advancedOpen,
    validation,
    optionsError,
    loadOptions,
    apply,
    reset,
    preset,
    defaults,
  };
}
