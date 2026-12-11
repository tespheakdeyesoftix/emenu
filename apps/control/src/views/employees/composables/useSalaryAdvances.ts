import {
  computed,
  onMounted,
  onScopeDispose,
  reactive,
  ref,
  shallowRef,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import { bookingDateAt } from "../../../../../../shared/booking";
import {
  bookingMoneyFactor,
  hasPrecision,
} from "../../../../../../shared/bookingQuote";
import {
  salaryAdvanceEndpoint,
  type SalaryAdvance,
  type SalaryAdvanceDetail,
  type SalaryAdvanceOptions,
} from "../../../../../../shared/employeeSalaryAdvance";
import type { PayrollCurrency } from "../../../../../../shared/employeePayroll";
import { payrollPeriod } from "./useEmployeePayroll";
import {
  employeeError,
  jsonRequest,
  useEmployeeClient,
} from "./employeeClient";

function parseMinor(value: string, currency: PayrollCurrency) {
  const number = Number(value);
  const amount = Math.round(number * bookingMoneyFactor(currency));
  return number > 0 &&
    Number.isSafeInteger(amount) &&
    hasPrecision(number, bookingMoneyFactor(currency))
    ? amount
    : 0;
}

export function useSalaryAdvances() {
  const { t, locale } = useI18n();
  const { store } = useEmployeeClient();
  const request = <T>(path: string, init?: RequestInit) =>
    store.request(`${salaryAdvanceEndpoint}${path}`, init) as Promise<T>;
  const report = (error: unknown) =>
    employeeError(error, t("advance.requestFailed"), locale.value);
  const today = () =>
    bookingDateAt(Date.now(), store.business.timezone || "UTC");
  const filters = reactive({
    q: "",
    branchId: "",
    status: "all",
    from: "",
    to: "",
  });
  const page = ref(1);
  const pageSize = 20;
  const data = shallowRef<{ advances: SalaryAdvance[]; total: number }>();
  const options = shallowRef<SalaryAdvanceOptions>();
  const error = ref("");
  const optionsError = ref("");
  const loading = ref(false);
  const detailsLoading = ref(false);
  const saving = ref(false);
  const dialogError = ref("");
  const mode = ref<"" | "edit" | "detail" | "repay">("");
  const active = shallowRef<SalaryAdvanceDetail>();
  const confirmation = ref<{ repaymentId?: string }>();
  const form = reactive({
    employeeId: "",
    branchId: "",
    currency: "USD" as PayrollCurrency,
    paymentTypeId: "",
    amount: "",
    advancedOn: "",
    reason: "",
  });
  const repayment = reactive({
    method: "direct" as "direct" | "payroll",
    paymentTypeId: "",
    amount: "",
    paidOn: "",
    reference: "",
    payslipId: "",
  });
  const controller = new AbortController();
  let listRequest: AbortController | undefined;
  let detailRequest: AbortController | undefined;
  onScopeDispose(() => {
    controller.abort();
    listRequest?.abort();
    detailRequest?.abort();
  });

  const branchOptions = computed(
    () =>
      options.value?.branches.map(({ id, name }) => ({
        label: name,
        value: id,
      })) ?? [],
  );
  const availableBranches = computed(() => {
    const ids = new Set(
      options.value?.employees.flatMap(({ branchIds }) => branchIds),
    );
    return branchOptions.value.filter(({ value }) => ids.has(value));
  });
  const employeeOptions = computed(() => {
    const branchId = form.employeeId ? "" : form.branchId;
    const choices =
      options.value?.employees
        .filter(
          (employee) => !branchId || employee.branchIds.includes(branchId),
        )
        .map(({ id, name, code }) => ({
          label: `${name} · ${code}`,
          value: id,
        })) ?? [];
    const advance = active.value?.advance;
    if (
      advance &&
      (!branchId || branchId === advance.branchId) &&
      !choices.some(({ value }) => value === advance.employeeId)
    )
      choices.push({
        label: `${advance.employeeName} · ${advance.employeeCode}`,
        value: advance.employeeId,
      });
    return choices;
  });
  const formBranches = computed(() => {
    if (!form.employeeId) return availableBranches.value;
    const employee = options.value?.employees.find(
      ({ id }) => id === form.employeeId,
    );
    const choices = branchOptions.value.filter(({ value }) =>
      employee?.branchIds.includes(value),
    );
    const advance = active.value?.advance;
    if (
      advance?.employeeId === form.employeeId &&
      !choices.some(({ value }) => value === advance.branchId)
    )
      choices.push({ value: advance.branchId, label: advance.branchName });
    return choices;
  });
  const payrollOptions = computed(() =>
    (active.value?.payroll ?? []).map((item) => ({
      value: item.payslipId,
      label: `${payrollPeriod(item)} · ${item.branchName}`,
    })),
  );
  function paymentTypesFor(currency: PayrollCurrency) {
    return (options.value?.paymentTypes ?? [])
      .filter((type) => !type.currency || type.currency === currency)
      .map(({ id, name }) => ({ label: name, value: id }));
  }
  const advancePaymentTypes = computed(() => {
    const choices = paymentTypesFor(form.currency);
    const advance = active.value?.advance;
    if (
      advance?.paymentTypeId &&
      advance.paymentTypeName &&
      !choices.some(({ value }) => value === advance.paymentTypeId)
    )
      choices.push({
        label: advance.paymentTypeName,
        value: advance.paymentTypeId,
      });
    return choices;
  });
  const repaymentPaymentTypes = computed(() =>
    active.value ? paymentTypesFor(active.value.advance.currency) : [],
  );
  const pageCount = computed(() =>
    Math.max(1, Math.ceil((data.value?.total ?? 0) / pageSize)),
  );
  const canCreate = computed(() => Boolean(options.value?.employees.length));
  const hasRepayments = computed(() =>
    Boolean(active.value?.repayments.length),
  );
  const amount = computed(() => parseMinor(form.amount, form.currency));
  const balance = computed(() => {
    const advance = active.value?.advance;
    return advance
      ? advance.amountMinor - advance.paidMinor - advance.scheduledMinor
      : 0;
  });
  const repayMinor = computed(() =>
    active.value
      ? parseMinor(repayment.amount, active.value.advance.currency)
      : 0,
  );
  const canSave = computed(() =>
    Boolean(
      form.employeeId &&
      formBranches.value.some(({ value }) => value === form.branchId) &&
      form.advancedOn &&
      amount.value &&
      (active.value || form.paymentTypeId),
    ),
  );
  const canRepay = computed(() => {
    const amount = repayMinor.value;
    return (
      amount > 0 &&
      amount <= balance.value &&
      (repayment.method === "payroll"
        ? amount <=
          (active.value?.payroll.find(
            ({ payslipId }) => payslipId === repayment.payslipId,
          )?.netMinor ?? 0)
        : Boolean(
            repayment.paymentTypeId &&
            repayment.paidOn &&
            active.value &&
            repayment.paidOn >= active.value.advance.advancedOn,
          ))
    );
  });

  async function loadOptions() {
    optionsError.value = "";
    try {
      options.value = await request("/options", { signal: controller.signal });
    } catch (cause) {
      if (!controller.signal.aborted) optionsError.value = report(cause);
    }
  }

  async function load(target = page.value) {
    listRequest?.abort();
    const current = new AbortController();
    listRequest = current;
    loading.value = true;
    error.value = "";
    const params = new URLSearchParams({
      ...filters,
      page: String(target),
      page_size: String(pageSize),
    });
    try {
      const result = await request<{
        advances: SalaryAdvance[];
        total: number;
      }>(`?${params}`, { signal: current.signal });
      if (current.signal.aborted) return;
      if (!result.advances.length && target > 1) return load(target - 1);
      data.value = result;
      page.value = target;
    } catch (cause) {
      if (!current.signal.aborted) error.value = report(cause);
    } finally {
      if (!current.signal.aborted) loading.value = false;
    }
  }

  watch(filters, (_value, _previous, onCleanup) => {
    const timer = setTimeout(() => void load(1), 250);
    onCleanup(() => clearTimeout(timer));
  });
  onMounted(() => {
    void loadOptions();
    void load();
  });

  function chooseEmployee(value: unknown) {
    const employeeId = typeof value === "string" ? value : "";
    if (employeeId === form.employeeId) return;
    const branchChosenFirst = form.employeeId ? "" : form.branchId;
    form.employeeId = employeeId;
    const employee = options.value?.employees.find(
      ({ id }) => id === form.employeeId,
    );
    form.branchId =
      formBranches.value.length === 1
        ? formBranches.value[0].value
        : (formBranches.value.find(({ value }) => value === branchChosenFirst)
            ?.value ??
          formBranches.value.find(
            ({ value }) => value === employee?.primaryBranchId,
          )?.value ??
          "");
  }

  function edit() {
    const advance = active.value?.advance;
    const currency =
      advance?.currency ??
      options.value?.currency ??
      (store.business.currency === "KHR" ? "KHR" : "USD");
    const paymentTypes = paymentTypesFor(currency);
    Object.assign(form, {
      employeeId: advance?.employeeId ?? "",
      branchId:
        advance?.branchId ??
        (availableBranches.value.length === 1
          ? availableBranches.value[0].value
          : ""),
      advancedOn: advance?.advancedOn ?? today(),
      currency,
      paymentTypeId:
        advance?.paymentTypeId ??
        (paymentTypes.length === 1 ? paymentTypes[0].value : ""),
      amount: advance
        ? String(advance.amountMinor / bookingMoneyFactor(advance.currency))
        : "",
      reason: advance?.reason ?? "",
    });
    dialogError.value = "";
    mode.value = "edit";
  }

  function create() {
    active.value = undefined;
    edit();
  }

  function close() {
    if (saving.value) return;
    detailRequest?.abort();
    detailsLoading.value = false;
    mode.value = "";
    active.value = undefined;
  }

  async function open(id: string) {
    detailRequest?.abort();
    const current = new AbortController();
    detailRequest = current;
    mode.value = "detail";
    active.value = undefined;
    dialogError.value = "";
    detailsLoading.value = true;
    try {
      const detail = await request<SalaryAdvanceDetail>(`/${id}`, {
        signal: current.signal,
      });
      if (!current.signal.aborted) active.value = detail;
    } catch (cause) {
      if (!current.signal.aborted) dialogError.value = report(cause);
    } finally {
      if (!current.signal.aborted) detailsLoading.value = false;
    }
  }

  function startRepay() {
    Object.assign(repayment, {
      method: "direct",
      paymentTypeId:
        repaymentPaymentTypes.value.length === 1
          ? repaymentPaymentTypes.value[0].value
          : "",
      amount: "",
      paidOn: today(),
      reference: "",
      payslipId:
        payrollOptions.value.length === 1 ? payrollOptions.value[0].value : "",
    });
    dialogError.value = "";
    mode.value = "repay";
  }

  async function mutate(operation: () => Promise<void>) {
    if (saving.value || store.isReadOnly) return;
    saving.value = true;
    dialogError.value = "";
    try {
      await operation();
      void load();
    } catch (cause) {
      dialogError.value = report(cause);
    } finally {
      saving.value = false;
    }
  }

  async function save() {
    if (!canSave.value) return;
    const advance = active.value?.advance;
    await mutate(async () => {
      const record = await request<SalaryAdvance>(
        advance ? `/${advance.id}` : "",
        jsonRequest(advance ? "PATCH" : "POST", {
          ...form,
          expectedCurrency: form.currency,
          amountMinor: amount.value,
          revision: advance?.revision,
        }),
      );
      await open(record.id);
    });
  }

  async function repay() {
    const advance = active.value?.advance;
    if (!advance || !canRepay.value) return;
    await mutate(async () => {
      active.value = await request(
        `/${advance.id}/repayments`,
        jsonRequest("POST", {
          ...repayment,
          amountMinor: repayMinor.value,
          revision: advance.revision,
        }),
      );
      mode.value = "detail";
    });
  }

  function confirm(repaymentId?: string) {
    dialogError.value = "";
    confirmation.value = { repaymentId };
  }

  async function remove() {
    const advance = active.value?.advance;
    const target = confirmation.value;
    if (!advance || !target) return;
    await mutate(async () => {
      const init = jsonRequest("DELETE", { revision: advance.revision });
      if (target.repaymentId)
        active.value = await request(
          `/${advance.id}/repayments/${target.repaymentId}`,
          init,
        );
      else {
        await request(`/${advance.id}`, init);
        mode.value = "";
        active.value = undefined;
      }
      confirmation.value = undefined;
    });
  }

  return {
    store,
    filters,
    page,
    pageCount,
    data,
    error,
    optionsError,
    loading,
    detailsLoading,
    saving,
    dialogError,
    mode,
    active,
    confirmation,
    form,
    repayment,
    branchOptions,
    formBranches,
    advancePaymentTypes,
    repaymentPaymentTypes,
    employeeOptions,
    payrollOptions,
    canCreate,
    hasRepayments,
    canSave,
    canRepay,
    balance,
    chooseEmployee,
    loadOptions,
    load,
    create,
    open,
    close,
    edit,
    save,
    startRepay,
    repay,
    confirm,
    remove,
  };
}
