import { toast } from "frappe-ui";
import { computed, onScopeDispose, ref, shallowRef, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute, useRouter } from "vue-router";
import { bookingDateAt } from "../../../../../../shared/booking";
import {
  payrollEndpoint,
  payrollComponents,
  type PayrollCurrency,
  type PayrollDecision,
  type PayrollDraftAction,
  type PayrollPayslip,
  type PayrollPayslipDetail,
  type PayrollRun,
  type PayrollRunDetail,
  type PayrollRunList,
} from "../../../../../../shared/employeePayroll";
import type { PayrollAttendanceCounts } from "../../../../../../shared/employeeAttendance";
import { ControlRequestError } from "../../../stores/admin";
import { useAttendanceQuery } from "./useAttendance";
import {
  employeeError,
  jsonRequest,
  useEmployeeClient,
} from "./employeeClient";
import { usePayrollGridEdits } from "./usePayrollGridEdits";

export { payrollPeriod, payrollStatusLabels } from "../payrollPresentation";

export type PayrollCurrencyTotals = {
  currency: PayrollCurrency;
  componentAmounts: Map<string, number>;
  netMinor: number;
};

export function payrollTotalsByCurrency(payslips: PayrollPayslip[]) {
  const byCurrency = new Map<PayrollCurrency, PayrollCurrencyTotals>();
  for (const { currency, componentAmounts, netMinor } of payslips) {
    const total = byCurrency.get(currency) ?? {
      currency,
      componentAmounts: new Map<string, number>(),
      netMinor: 0,
    };
    total.netMinor += netMinor;
    for (const [code, amount] of Object.entries(componentAmounts)) {
      total.componentAmounts.set(
        code,
        (total.componentAmounts.get(code) ?? 0) + amount,
      );
    }
    byCurrency.set(currency, total);
  }
  return [...byCurrency.values()].sort((a, b) =>
    b.currency.localeCompare(a.currency),
  );
}

export function usePayrollComponentLabel() {
  const { t } = useI18n();
  return ({ code, label }: { code: string; label: string }) => {
    const builtIn = payrollComponents[code as keyof typeof payrollComponents];
    return builtIn && builtIn.label === label
      ? t(`payroll.codes.${code}`)
      : label;
  };
}

export function useEmployeePayroll() {
  const { t, locale } = useI18n();
  const { store } = useEmployeeClient();
  const route = useRoute();
  const router = useRouter();
  const payrollId = computed(() =>
    typeof route.params.payrollId === "string" ? route.params.payrollId : "",
  );
  const controller = new AbortController();
  let routeRequest: AbortController | undefined;
  onScopeDispose(() => {
    controller.abort();
    routeRequest?.abort();
  });
  const list = shallowRef<PayrollRunList>();
  const current = shallowRef<PayrollRunDetail>();
  const totals = computed(() =>
    payrollTotalsByCurrency(current.value?.payslips ?? []),
  );
  const grid = usePayrollGridEdits(current);
  const slip = shallowRef<PayrollPayslipDetail>();
  const slipOpen = ref(false);
  const slipCommissionCode = ref("");
  const error = ref("");
  const slipError = ref("");
  const inlineError = ref("");
  const loading = ref(false);
  const saving = ref(false);
  const slipLoading = ref(false);
  const page = ref(1);
  const pageSize = 20;
  const today = () =>
    bookingDateAt(Date.now(), store.business.timezone || "UTC");
  const runPath = (id: string) =>
    `${payrollEndpoint}/${encodeURIComponent(id)}`;
  const attendance = useAttendanceQuery<PayrollAttendanceCounts>(() =>
    current.value
      ? `${runPath(current.value.run.id)}/attendance?revision=${current.value.run.revision}`
      : "",
  );
  const reportError = (cause: unknown) =>
    employeeError(cause, t("payroll.requestFailed"), locale.value);
  const runRequest = <T>(url: string, request?: RequestInit): Promise<T> =>
    store.request(url, { ...request, signal: controller.signal });
  const payslipPath = (runId: string, id: string) =>
    `${runPath(runId)}/payslips/${encodeURIComponent(id)}`;
  const updateDraftPayslip = (
    run: PayrollRun,
    id: string,
    input: PayrollDraftAction,
  ) =>
    runRequest<PayrollPayslipDetail>(
      payslipPath(run.id, id),
      jsonRequest("PATCH", { ...input, revision: run.revision }),
    );

  function applyPayslip(updated: PayrollPayslipDetail) {
    if (current.value?.run.id !== updated.run.id) return;
    current.value = {
      ...current.value,
      run: updated.run,
      payslips: current.value.payslips.map((item) =>
        item.id === updated.payslip.id
          ? { ...updated.payslip, refundReviews: updated.refunds.length }
          : item,
      ),
    };
  }

  async function loadLocation(nextPage = page.value) {
    routeRequest?.abort();
    const request = new AbortController();
    routeRequest = request;
    const id = payrollId.value;
    loading.value = true;
    error.value = "";
    try {
      if (id) {
        const run = (await store.request(runPath(id), {
          signal: request.signal,
        })) as PayrollRunDetail;
        if (!request.signal.aborted) current.value = run;
      } else {
        const runs = (await store.request(
          `${payrollEndpoint}?page=${nextPage}&page_size=${pageSize}`,
          { signal: request.signal },
        )) as PayrollRunList;
        if (!request.signal.aborted) {
          list.value = runs;
          page.value = nextPage;
        }
      }
    } catch (cause) {
      if (!request.signal.aborted) error.value = reportError(cause);
    } finally {
      if (!request.signal.aborted) loading.value = false;
    }
  }

  function navigatePayroll(id = "") {
    return router.push({ name: "employeePayroll", params: { payrollId: id } });
  }

  async function saveRun(
    action:
      | "create"
      | "refresh"
      | "recalculate-basic-salary"
      | "recalculate-salary-deductions"
      | PayrollDecision
      | "delete",
    period?: { month: string; branchId: string },
    note?: string,
  ) {
    if (store.isReadOnly || saving.value || loading.value || grid.dirty.value)
      return false;
    const run = current.value?.run;
    if (action !== "create" && !run) return false;
    saving.value = true;
    error.value = "";
    let nextRunId: string | undefined;
    try {
      if (action === "delete" && run) {
        await runRequest(
          runPath(run.id),
          jsonRequest("DELETE", { revision: run.revision }),
        );
        nextRunId = "";
      } else if (action === "create") {
        const detail = await runRequest<PayrollRunDetail>(
          payrollEndpoint,
          jsonRequest("POST", period),
        );
        nextRunId = detail.run.id;
      } else if (run) {
        current.value = await runRequest<PayrollRunDetail>(
          `${runPath(run.id)}/${action}`,
          jsonRequest("POST", { revision: run.revision, note }),
        );
      }
    } catch (cause) {
      error.value = reportError(cause);
      return false;
    } finally {
      saving.value = false;
    }
    if (nextRunId !== undefined) await navigatePayroll(nextRunId);
    return true;
  }

  async function openSlip(id: string, commissionCode = "") {
    const run = current.value?.run;
    if (!run || loading.value || slipLoading.value || saving.value) return;
    slip.value = undefined;
    slipError.value = "";
    slipCommissionCode.value = commissionCode;
    slipOpen.value = slipLoading.value = true;
    const signal = routeRequest?.signal;
    try {
      const detail = (await store.request(payslipPath(run.id, id), {
        signal,
      })) as PayrollPayslipDetail;
      if (!signal?.aborted) slip.value = detail;
    } catch (cause) {
      if (!signal?.aborted) slipError.value = reportError(cause);
    } finally {
      if (!signal?.aborted) slipLoading.value = false;
    }
  }

  async function saveSlip(
    input:
      | PayrollDraftAction
      | { paidOn: string; method: string; reference: string },
  ) {
    const detail = slip.value;
    if (!detail || store.isReadOnly || saving.value) return false;
    saving.value = true;
    slipError.value = "";
    const path = payslipPath(detail.run.id, detail.payslip.id);
    try {
      if ("action" in input) {
        slip.value = await updateDraftPayslip(
          detail.run,
          detail.payslip.id,
          input,
        );
      } else {
        slip.value = await runRequest<PayrollPayslipDetail>(
          `${path}/payment`,
          jsonRequest("POST", input),
        );
      }
      applyPayslip(slip.value);
      return true;
    } catch (cause) {
      slipError.value = reportError(cause);
      return false;
    } finally {
      saving.value = false;
    }
  }

  async function recalculatePayslipSalary(payslipId: string) {
    const payroll = current.value;
    if (
      !payroll?.run.allowedActions?.includes("edit") ||
      !payroll.payslips.some(
        ({ id, needsBase }) => id === payslipId && needsBase,
      ) ||
      store.isReadOnly ||
      saving.value
    )
      return;
    const { run } = payroll;
    const action = { action: "recalculate-basic-salary" } as const;
    saving.value = true;
    try {
      let updated: PayrollPayslipDetail;
      try {
        updated = await updateDraftPayslip(run, payslipId, action);
      } catch (cause) {
        if (!(cause instanceof ControlRequestError) || cause.status !== 409)
          throw cause;
        const latest = await runRequest<PayrollRunDetail>(runPath(run.id));
        if (current.value?.run.id !== run.id) return;
        current.value = latest;
        if (
          latest.run.revision === run.revision ||
          !latest.run.allowedActions?.includes("edit") ||
          !latest.payslips.some(
            ({ id, needsBase }) => id === payslipId && needsBase,
          )
        )
          throw cause;
        updated = await updateDraftPayslip(latest.run, payslipId, action);
      }
      applyPayslip(updated);
    } catch (cause) {
      if (!controller.signal.aborted)
        toast.error(
          t("payroll.salarySavedSyncFailed", { reason: reportError(cause) }),
        );
    } finally {
      saving.value = false;
    }
  }

  function discardComponents() {
    grid.discard();
    inlineError.value = "";
  }

  async function saveComponents() {
    const run = current.value?.run;
    const payslips = grid.changes.value;
    if (
      !run ||
      !payslips?.length ||
      !run.allowedActions?.includes("edit") ||
      store.isReadOnly ||
      saving.value ||
      loading.value
    )
      return false;
    saving.value = true;
    inlineError.value = "";
    try {
      current.value = await runRequest<PayrollRunDetail>(
        `${runPath(run.id)}/components`,
        jsonRequest("PATCH", {
          revision: run.revision,
          payslips,
        }),
      );
      discardComponents();
      return true;
    } catch (cause) {
      inlineError.value = reportError(cause);
      return false;
    } finally {
      saving.value = false;
    }
  }

  watch(
    payrollId,
    () => {
      current.value = undefined;
      slip.value = undefined;
      slipOpen.value = slipLoading.value = false;
      slipCommissionCode.value = "";
      inlineError.value = "";
      void loadLocation();
    },
    { immediate: true },
  );
  return {
    store,
    list,
    current,
    totals,
    attendance,
    payrollId,
    slip,
    slipOpen,
    slipCommissionCode,
    error,
    slipError,
    inlineError,
    loading,
    saving,
    slipLoading,
    page,
    pageSize,
    today,
    loadLocation,
    navigatePayroll,
    saveRun,
    openSlip,
    saveSlip,
    recalculatePayslipSalary,
    grid,
    discardComponents,
    saveComponents,
  };
}
