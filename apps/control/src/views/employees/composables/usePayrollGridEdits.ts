import { computed, reactive, watch, type ShallowRef } from "vue";
import {
  bookingMoneyFactor,
  hasPrecision,
} from "../../../../../../shared/bookingQuote";
import {
  isPayrollGridAmountReadOnly,
  type PayrollGridEdit,
  type PayrollPayslip,
  type PayrollRunDetail,
} from "../../../../../../shared/employeePayroll";

function originalValue(payslip: PayrollPayslip, code: string) {
  if (code === "BASIC_SALARY" && payslip.missingBase) return "";
  const factor = bookingMoneyFactor(payslip.currency);
  return ((payslip.componentAmounts[code] ?? 0) / factor).toFixed(
    factor === 100 ? 2 : 0,
  );
}

function parseAmount(value: string, payslip: PayrollPayslip) {
  const text = value.trim();
  const amount = Number(text);
  const factor = bookingMoneyFactor(payslip.currency);
  const minor = Math.round(amount * factor);
  return /^(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)$/.test(text) &&
    hasPrecision(amount, factor) &&
    Number.isSafeInteger(minor)
    ? minor
    : null;
}

export function usePayrollGridEdits(
  current: ShallowRef<PayrollRunDetail | undefined>,
) {
  const drafts = reactive(new Map<string, Map<string, string>>());
  const dirty = computed(() => drafts.size > 0);
  const changes = computed((): PayrollGridEdit[] | null => {
    const edits: PayrollGridEdit[] = [];
    for (const payslip of current.value?.payslips ?? []) {
      const values = drafts.get(payslip.id);
      if (!values) continue;
      const amounts: PayrollGridEdit["amounts"] = [];
      for (const [code, value] of values) {
        const amountMinor = parseAmount(value, payslip);
        if (amountMinor === null) return null;
        amounts.push({ code, amountMinor });
      }
      edits.push({ payslipId: payslip.id, amounts });
    }
    return edits;
  });

  function amountValue(payslip: PayrollPayslip, code: string) {
    return drafts.get(payslip.id)?.get(code) ?? originalValue(payslip, code);
  }

  function invalidAmount(payslip: PayrollPayslip, code: string) {
    const value = drafts.get(payslip.id)?.get(code);
    return value !== undefined && parseAmount(value, payslip) === null;
  }

  function setAmount(payslip: PayrollPayslip, code: string, value: string) {
    if (isPayrollGridAmountReadOnly(code)) return;
    const next = new Map(drafts.get(payslip.id));
    const original = originalValue(payslip, code);
    if (
      value === original ||
      (original &&
        parseAmount(value, payslip) === (payslip.componentAmounts[code] ?? 0))
    )
      next.delete(code);
    else next.set(code, value);
    if (next.size) drafts.set(payslip.id, next);
    else drafts.delete(payslip.id);
  }

  function resetAmount(payslip: PayrollPayslip, code: string) {
    setAmount(payslip, code, originalValue(payslip, code));
  }

  function discard() {
    drafts.clear();
  }

  watch(() => current.value?.run.id, discard);
  return {
    dirty,
    changes,
    amountValue,
    invalidAmount,
    setAmount,
    resetAmount,
    discard,
  };
}
