import { computed, ref, watch, type Ref } from "vue";
import {
  saleInputAmount,
  saleMinorAmount,
  validSaleDate,
  type SaleFormContext,
  type SaleFormDraft,
  type SaleFormQuote,
  type SaleFormRecord,
  type SalePaymentDraft,
} from "../saleForm";
import type { SupportedCurrency } from "../../../utils/currency";
import { formatBusinessDate } from "../../../utils/salesTable";

export function useSalePayments(
  draft: Ref<SaleFormDraft>,
  context: Ref<SaleFormContext | null>,
  quote: Ref<SaleFormQuote | null>,
  currency: Ref<SupportedCurrency>,
  record: Ref<SaleFormRecord | null>,
) {
  const paymentDraft = ref<SalePaymentDraft | null>(null);
  const editingPaymentKey = ref("");
  const showPaymentHistory = ref(false);
  const paymentEditorOpen = computed(() => Boolean(paymentDraft.value));
  const paymentChoices = computed(() =>
    (context.value?.payment_types ?? []).map((type) => ({
      value: type.id,
      label: type.name,
    })),
  );
  function validPayment(payment: SalePaymentDraft) {
    const amount = saleMinorAmount(payment.amount, payment.currency);
    return Boolean(
      Number.isSafeInteger(amount) &&
      amount > 0 &&
      validSaleDate(payment.paymentDate) &&
      payment.reference.length <= 160 &&
      context.value?.payment_types.some(
        (type) =>
          type.id === payment.paymentTypeId &&
          (!type.currency || type.currency === payment.currency),
      ),
    );
  }
  const paymentsValid = computed(() =>
    draft.value.payments.every(validPayment),
  );
  // Sum each currency before rounding, just as the server's payment engine does.
  function totalInSaleCurrency(rows: SalePaymentDraft[]) {
    const sums = { USD: 0, KHR: 0 };
    record.value?.payments.forEach((payment) => {
      sums[payment.currency] += payment.amount_minor;
    });
    rows.forEach((row) => {
      sums[row.currency] += saleMinorAmount(row.amount, row.currency);
    });
    const other = currency.value === "USD" ? "KHR" : "USD";
    const rate =
      Number(record.value?.secondary_exchange_rate) ||
      context.value?.secondary_exchange_rate ||
      1;
    return (
      sums[currency.value] +
      Math.round((sums[other] * (currency.value === "USD" ? 100 : 0.01)) / rate)
    );
  }
  const otherPayments = computed(() =>
    draft.value.payments.filter((row) => row.key !== editingPaymentKey.value),
  );
  const paymentEditorBalance = computed(() =>
    Math.max(
      0,
      (quote.value?.balance_minor ?? 0) +
        totalInSaleCurrency(draft.value.payments) -
        totalInSaleCurrency(otherPayments.value),
    ),
  );
  const paymentExceedsBalance = computed(() =>
    Boolean(
      paymentDraft.value &&
      validPayment(paymentDraft.value) &&
      totalInSaleCurrency([...otherPayments.value, paymentDraft.value]) >
        (quote.value?.balance_minor ?? 0) +
          totalInSaleCurrency(draft.value.payments),
    ),
  );
  const paymentDraftValid = computed(() =>
    Boolean(
      paymentDraft.value &&
      validPayment(paymentDraft.value) &&
      quote.value &&
      !paymentExceedsBalance.value,
    ),
  );
  const paymentCurrencyFixed = computed(() =>
    Boolean(
      context.value?.payment_types.find(
        (type) => type.id === paymentDraft.value?.paymentTypeId,
      )?.currency,
    ),
  );
  function fillPaymentBalance() {
    const payment = paymentDraft.value;
    if (!payment) return;
    const rate =
      Number(record.value?.secondary_exchange_rate) ||
      context.value?.secondary_exchange_rate ||
      1;
    let amount = paymentEditorBalance.value;
    if (payment.currency !== currency.value)
      amount = Math.floor(
        amount * (payment.currency === "KHR" ? rate / 100 : rate * 100),
      );
    payment.amount = saleInputAmount(amount, payment.currency);
    if (paymentExceedsBalance.value && amount > 0)
      payment.amount = saleInputAmount(amount - 1, payment.currency);
  }
  function addPayment() {
    const type = context.value?.payment_types[0];
    if (!type || !quote.value || draft.value.payments.length >= 60) return;
    editingPaymentKey.value = "";
    paymentDraft.value = {
      key: crypto.randomUUID(),
      paymentTypeId: type.id,
      currency: type.currency || currency.value,
      amount: "",
      paymentDate: context.value?.business_date || draft.value.postingDate,
      reference: "",
    };
    fillPaymentBalance();
  }
  function editPayment(payment: SalePaymentDraft) {
    editingPaymentKey.value = payment.key;
    paymentDraft.value = { ...payment };
  }
  function closePaymentEditor() {
    paymentDraft.value = null;
    editingPaymentKey.value = "";
  }
  function applyPayment() {
    if (!paymentDraftValid.value || !paymentDraft.value) return;
    const original = draft.value.payments.find(
      (row) => row.key === editingPaymentKey.value,
    );
    if (editingPaymentKey.value && !original) return;
    if (original) Object.assign(original, paymentDraft.value);
    else if (draft.value.payments.length < 60)
      draft.value.payments.push({ ...paymentDraft.value });
    closePaymentEditor();
  }
  function changePaymentType(payment: SalePaymentDraft, id: string) {
    payment.paymentTypeId = id;
    const type = context.value?.payment_types.find((type) => type.id === id);
    payment.currency = type?.currency || currency.value;
    payment.amount = "";
  }
  function changePaymentCurrency(payment: SalePaymentDraft, value: string) {
    payment.currency = value === "KHR" ? "KHR" : "USD";
    payment.amount = "";
  }
  function removePayment(key: string) {
    draft.value.payments = draft.value.payments.filter(
      (payment) => payment.key !== key,
    );
  }
  const paymentRows = computed(() => [
    ...(record.value?.payments ?? []).map((payment) => ({
      key: payment.id,
      method: payment.payment_type_name,
      date: formatBusinessDate(payment.payment_date),
      currency: payment.currency,
      amountMinor: payment.amount_minor,
      reference: payment.reference,
      draft: null,
    })),
    ...draft.value.payments.map((payment) => ({
      key: payment.key,
      method:
        paymentChoices.value.find(
          (choice) => choice.value === payment.paymentTypeId,
        )?.label || "—",
      date: formatBusinessDate(payment.paymentDate),
      currency: payment.currency,
      amountMinor: saleMinorAmount(payment.amount, payment.currency),
      reference: payment.reference,
      draft: payment,
    })),
  ]);
  const visiblePaymentRows = computed(() =>
    paymentRows.value.filter(
      (row, index) => showPaymentHistory.value || row.draft || index < 3,
    ),
  );
  const hiddenPaymentCount = computed(
    () => paymentRows.value.length - visiblePaymentRows.value.length,
  );
  watch(draft, () => {
    closePaymentEditor();
    showPaymentHistory.value = false;
  });
  return {
    paymentChoices,
    paymentsValid,
    addPayment,
    changePaymentType,
    changePaymentCurrency,
    removePayment,
    paymentDraft,
    paymentEditorOpen,
    editingPaymentKey,
    paymentDraftValid,
    paymentExceedsBalance,
    paymentCurrencyFixed,
    paymentEditorBalance,
    fillPaymentBalance,
    editPayment,
    applyPayment,
    closePaymentEditor,
    paymentRows,
    visiblePaymentRows,
    hiddenPaymentCount,
    showPaymentHistory,
  };
}
