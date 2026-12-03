import { computed, ref, watch, type Ref } from "vue";
import { saleMinorAmount, type SaleFormDraft } from "../saleForm";
import type { SupportedCurrency } from "../../../utils/currency";

export function useSaleBillDiscount(
  draft: Ref<SaleFormDraft>,
  currency: Readonly<Ref<SupportedCurrency>>,
) {
  const billDiscountPopoverOpen = ref(false);
  const billDiscountValid = computed(() => {
    const {
      billDiscountMode: mode,
      billDiscountValue: raw,
      billDiscountNote: note,
    } = draft.value;
    if (mode === "none") return true;
    const value = Number(raw);
    if (raw === "" || !Number.isFinite(value) || value < 0 || note.length > 500)
      return false;
    if (value === 0) return true;
    const amount =
      mode === "percent"
        ? Math.round(value * 100)
        : saleMinorAmount(raw, currency.value);
    return (
      Number.isSafeInteger(amount) &&
      amount > 0 &&
      (mode !== "percent" || value <= 100)
    );
  });
  const billDiscountPayload = computed(() => {
    const draftValue = draft.value;
    if (
      !billDiscountValid.value ||
      draftValue.billDiscountMode === "none" ||
      Number(draftValue.billDiscountValue) === 0
    )
      return null;
    return {
      ...(draftValue.billDiscountMode === "percent"
        ? {
            percent_bps: Math.round(Number(draftValue.billDiscountValue) * 100),
          }
        : {
            amount_minor: saleMinorAmount(
              draftValue.billDiscountValue,
              currency.value,
            ),
          }),
      note: draftValue.billDiscountNote,
    };
  });
  function setBillDiscountMode(value: string) {
    if (!["none", "amount", "percent"].includes(value)) return;
    draft.value.billDiscountMode = value as SaleFormDraft["billDiscountMode"];
    draft.value.billDiscountValue = 0;
    if (value === "none") draft.value.billDiscountNote = "";
    if (value === "none") billDiscountPopoverOpen.value = false;
  }
  function setBillDiscountPopoverOpen(value: boolean) {
    if (value && draft.value.billDiscountMode === "none")
      setBillDiscountMode("amount");
    billDiscountPopoverOpen.value = value;
  }
  watch(draft, () => {
    billDiscountPopoverOpen.value = false;
  });
  return {
    billDiscountValid,
    billDiscountPayload,
    setBillDiscountMode,
    billDiscountPopoverOpen,
    setBillDiscountPopoverOpen,
  };
}
