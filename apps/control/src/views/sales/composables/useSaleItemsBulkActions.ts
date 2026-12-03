import { computed, ref, watch, type Ref } from "vue";
import {
  emptySaleLine,
  saleMinorAmount,
  type SaleFormDraft,
  type SaleFormLine,
  type SaleFormQuote,
} from "../saleForm";
import { useSaleItems } from "./useSaleItems";

const emptyBulkDraft = () => ({
  applyQuantity: false,
  quantity: "1",
  applyPrice: false,
  price: "0",
  applyDiscount: false,
  discountMode: "amount",
  discountValue: "0",
  discountNote: "",
  applyNote: false,
  note: "",
});

export function useSaleItemsBulkActions(source: {
  draft: Ref<SaleFormDraft>;
  currency: Readonly<Ref<"USD" | "KHR">>;
  disabled: Readonly<Ref<boolean>>;
  quote: Readonly<Ref<SaleFormQuote | null>>;
  pageLines: Readonly<Ref<SaleFormLine[]>>;
}) {
  const selectedKeys = ref(new Set<string>());
  const bulkEditorOpen = ref(false);
  const bulkDraft = ref(emptyBulkDraft());
  const items = useSaleItems(source.draft, source.currency);
  const selectedRows = computed(() =>
    source.draft.value.lines.filter((line) => selectedKeys.value.has(line.key)),
  );
  const selectedProducts = computed(() =>
    selectedRows.value.filter((line) => line.productId),
  );
  const selectedCount = computed(() => selectedRows.value.length);
  const allPageSelected = computed(
    () =>
      source.pageLines.value.length > 0 &&
      source.pageLines.value.every((line) => selectedKeys.value.has(line.key)),
  );
  const somePageSelected = computed(
    () =>
      !allPageSelected.value &&
      source.pageLines.value.some((line) => selectedKeys.value.has(line.key)),
  );
  const canChangePrice = computed(() =>
    selectedProducts.value.some((line) => !line.isFree),
  );
  function canDiscount(line: SaleFormLine, quote = source.quote.value) {
    const allowed = quote?.lines.find(
      (row) => row.line_key === line.key,
    )?.allow_discount;
    return (
      !line.isFree &&
      (allowed === undefined
        ? line.product?.allow_discount === true
        : allowed === 1)
    );
  }
  const discountableCount = computed(
    () => selectedProducts.value.filter((line) => canDiscount(line)).length,
  );
  function selectRow(key: string, value: boolean) {
    if (
      source.disabled.value ||
      !source.draft.value.lines.some((line) => line.key === key)
    )
      return;
    const keys = new Set(selectedKeys.value);
    if (value) keys.add(key);
    else keys.delete(key);
    selectedKeys.value = keys;
  }
  function selectPage(value: boolean) {
    if (source.disabled.value) return;
    const keys = new Set(selectedKeys.value);
    for (const line of source.pageLines.value) {
      if (value) keys.add(line.key);
      else keys.delete(line.key);
    }
    selectedKeys.value = keys;
  }
  function selectAll() {
    if (!source.disabled.value)
      selectedKeys.value = new Set(
        source.draft.value.lines.map((line) => line.key),
      );
  }
  function clearSelection() {
    selectedKeys.value = new Set();
  }
  function deleteSelected() {
    if (source.disabled.value || !selectedCount.value) return;
    source.draft.value.lines = source.draft.value.lines.filter(
      (line) => !selectedKeys.value.has(line.key),
    );
    if (!source.draft.value.lines.length)
      source.draft.value.lines.push(emptySaleLine());
    clearSelection();
    bulkEditorOpen.value = false;
  }
  function openBulkEditor() {
    if (source.disabled.value || !selectedProducts.value.length) return;
    bulkDraft.value = emptyBulkDraft();
    bulkEditorOpen.value = true;
  }
  const bulkValid = computed(() => {
    const edit = bulkDraft.value;
    if (!selectedProducts.value.length || source.disabled.value) return false;
    if (!(
      edit.applyQuantity ||
      edit.applyNote ||
      (edit.applyPrice && canChangePrice.value) ||
      (edit.applyDiscount && discountableCount.value)
    ))
      return false;
    if (
      edit.applyQuantity &&
      (edit.quantity === "" ||
        !Number.isFinite(Number(edit.quantity)) ||
        Number(edit.quantity) < 0.001 ||
        Number(edit.quantity) > 999 ||
        Math.round(Number(edit.quantity) * 1000) / 1000 !==
          Number(edit.quantity))
    )
      return false;
    if (
      edit.applyPrice &&
      (edit.price === "" ||
        !Number.isSafeInteger(
          saleMinorAmount(edit.price, source.currency.value),
        ) ||
        Number(edit.price) < 0)
    )
      return false;
    if (
      edit.applyDiscount &&
      (edit.discountValue === "" ||
        !Number.isFinite(Number(edit.discountValue)) ||
        Number(edit.discountValue) < 0 ||
        !["amount", "percent"].includes(edit.discountMode) ||
        (edit.discountMode === "percent"
          ? Number(edit.discountValue) > 100
          : !Number.isSafeInteger(
              saleMinorAmount(edit.discountValue, source.currency.value),
            )) ||
        edit.discountNote.length > 250)
    )
      return false;
    return !edit.applyNote || edit.note.length <= 500;
  });
  function applyBulkEdit() {
    if (!bulkValid.value) return;
    const edit = bulkDraft.value;
    // Capture eligibility before mutating rows: the first edit invalidates the quote.
    const quote = source.quote.value;
    const updates = selectedProducts.value.map((line) => {
      const updated = { ...line };
      if (edit.applyQuantity) updated.quantity = edit.quantity;
      if (edit.applyPrice && !line.isFree)
        items.changePrice(updated, edit.price);
      if (edit.applyDiscount && canDiscount(line, quote)) {
        items.setLineDiscountMode(updated, edit.discountMode);
        items.changeLineDiscount(updated, edit.discountValue);
        updated.discountNote = Number(edit.discountValue)
          ? edit.discountNote
          : "";
      }
      if (edit.applyNote) updated.note = edit.note;
      return { line, updated };
    });
    for (const { line, updated } of updates) Object.assign(line, updated);
    bulkEditorOpen.value = false;
  }
  watch(source.draft, () => {
    clearSelection();
    bulkEditorOpen.value = false;
  });
  watch(
    () => source.draft.value.lines.map((line) => line.key),
    (keys) => {
      selectedKeys.value = new Set(
        [...selectedKeys.value].filter((key) => keys.includes(key)),
      );
      if (!selectedCount.value) bulkEditorOpen.value = false;
    },
    { flush: "sync" },
  );
  return {
    selectedKeys,
    selectedRows,
    selectedProducts,
    selectedCount,
    allPageSelected,
    somePageSelected,
    selectRow,
    selectPage,
    selectAll,
    clearSelection,
    deleteSelected,
    bulkEditorOpen,
    bulkDraft,
    bulkValid,
    canChangePrice,
    discountableCount,
    openBulkEditor,
    applyBulkEdit,
  };
}
export type SaleItemsBulkActions = ReturnType<typeof useSaleItemsBulkActions>;
