import { computed, onBeforeUnmount, onMounted, reactive, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  addBookingDays,
  bookingDateAt,
} from "../../../../../../../shared/booking";
import {
  payrollSummaryStatuses,
  validPayrollSummaryRange,
  type PayrollSummaryFilters,
  type PayrollSummaryOptions,
} from "../../../../../../../shared/payrollSummaryReport";
import { useAdminStore } from "../../../../stores/admin";
import { formatBusinessDate } from "../../../../utils/salesTable";
import { payrollStatusLabels } from "../../payrollPresentation";

export type PayrollSummaryPreset = "today" | "week" | "month";

export function usePayrollSummaryFilters(onApply: () => void, filterTrigger = "payroll-summary-filter-trigger") {
  const { t } = useI18n();
  const store = useAdminStore();
  const branches = ref<PayrollSummaryOptions["branches"]>([]);
  const today = () =>
    bookingDateAt(Date.now(), store.business.timezone || "Asia/Phnom_Penh");
  const defaultBranch = () =>
    branches.value.length === 1
      ? branches.value[0].id
      : branches.value.some((branch) => branch.id === store.defaultBranchId)
        ? store.defaultBranchId
        : "";
  function defaults(): PayrollSummaryFilters {
    const to = today();
    return {
      from: to.slice(0, 8) + "01",
      to,
      branchId: defaultBranch(),
      status: "",
      employee: "",
    };
  }
  const draft = reactive(defaults());
  const applied = ref(defaults());
  const dirty = computed(
    () => JSON.stringify(draft) !== JSON.stringify(applied.value),
  );
  const validation = ref("");
  const filterSheetOpen = ref(false);
  const advancedOpen = ref(false);
  const media = window.matchMedia("(max-width: 767px)");
  const mobile = ref(media.matches);
  function updateMedia() {
    mobile.value = media.matches;
    if (!mobile.value) filterSheetOpen.value = false;
  }
  onMounted(() => media.addEventListener("change", updateMedia));
  onBeforeUnmount(() => media.removeEventListener("change", updateMedia));

  const branchOptions = computed(() => [
    { value: "", label: t("payroll.allBranches") },
    ...branches.value.map(({ id, name }) => ({ value: id, label: name })),
  ]);
  const statusOptions = computed(() => [
    { value: "", label: t("payrollSummary.allStatuses") },
    ...payrollSummaryStatuses.map((value) => ({
      value,
      label: t(payrollStatusLabels[value]),
    })),
  ]);
  function apply() {
    if (!validPayrollSummaryRange(draft.from, draft.to)) {
      validation.value = t("saleSummary.invalidRange");
      return;
    }
    validation.value = "";
    draft.employee = draft.employee.trim();
    if (branches.value.length === 1) draft.branchId = branches.value[0].id;
    applied.value = { ...draft };
    filterSheetOpen.value = advancedOpen.value = false;
    onApply();
  }
  function reset() {
    Object.assign(draft, defaults());
    apply();
  }
  function preset(value: PayrollSummaryPreset) {
    draft.to = today();
    draft.from =
      value === "today"
        ? draft.to
        : value === "week"
          ? addBookingDays(draft.to, -6)
          : draft.to.slice(0, 8) + "01";
  }
  function openAdvancedSearch() {
    filterSheetOpen.value = false;
    advancedOpen.value = true;
  }
  function restoreFilterFocus() {
    if (!advancedOpen.value)
      document.getElementById(filterTrigger)?.focus();
  }
  function restoreAdvancedFocus() {
    document
      .getElementById(
        mobile.value
          ? filterTrigger
          : "payroll-summary-advanced",
      )
      ?.focus();
  }
  const dateScope = computed(() =>
    t("saleSummary.scope", {
      from: formatBusinessDate(applied.value.from),
      to: formatBusinessDate(applied.value.to),
    }),
  );

  return {
    draft,
    applied,
    dirty,
    validation,
    branches,
    branchOptions,
    statusOptions,
    mobile,
    filterSheetOpen,
    advancedOpen,
    openAdvancedSearch,
    restoreFilterFocus,
    restoreAdvancedFocus,
    dateScope,
    defaultBranch,
    apply,
    reset,
    preset,
  };
}
