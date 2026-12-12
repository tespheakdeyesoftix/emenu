import { computed, ref, watch, type Ref } from "vue";
import type { PayrollRunDetail } from "../../../../../../shared/employeePayroll";

export function usePayrollPaymentSelection(
  current: Ref<PayrollRunDetail | undefined>,
  readOnly: () => boolean,
) {
  const selectedPaymentIds = ref<string[]>([]);
  const canSelectPayments = computed(() =>
    Boolean(
      current.value?.run.finalizedAt &&
      !readOnly() &&
      current.value.run.allowedActions?.some(
        (action) => action === "record-payment" || action === "cancel-payment",
      ),
    ),
  );
  const selectable = computed(() =>
    canSelectPayments.value
      ? (current.value?.payslips ?? []).filter(
          (p) =>
            p.netMinor > 0 &&
            current.value?.run.allowedActions?.includes(
              p.paidOn ? "cancel-payment" : "record-payment",
            ),
        )
      : [],
  );
  const selectedPaymentPayslips = computed(() => {
    const ids = new Set(selectedPaymentIds.value);
    return selectable.value.filter((p) => ids.has(p.id));
  });
  const selectedPayments = computed(() =>
    selectedPaymentPayslips.value.filter((p) => !p.paidOn),
  );
  const selectedRecordedPayments = computed(() =>
    selectedPaymentPayslips.value.filter((p) => p.paidOn),
  );
  watch(selectable, (rows) => {
    const ids = new Set(rows.map((p) => p.id));
    selectedPaymentIds.value = selectedPaymentIds.value.filter((id) =>
      ids.has(id),
    );
  });
  function clearPaymentSelection(ids: string[]) {
    const completed = new Set(ids);
    selectedPaymentIds.value = selectedPaymentIds.value.filter(
      (id) => !completed.has(id),
    );
  }
  return {
    selectedPaymentIds,
    canSelectPayments,
    selectedPaymentPayslips,
    selectedPayments,
    selectedRecordedPayments,
    clearPaymentSelection,
  };
}
