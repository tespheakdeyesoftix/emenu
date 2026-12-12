import { computed, onScopeDispose, ref, type Ref } from "vue";
import type { SupportedCurrency } from "../../../utils/currency";
import {
  validSaleLine,
  type SaleFormDraft,
  type SaleFormLine,
} from "../saleForm";
import type { saleFormApi, SaleFormScope } from "../services/saleFormApi";
import {
  saleServiceDuration,
  validSaleAssignments,
} from "../saleEmployeeAssignments";
import {
  changeSaleDiscountPercent,
  setSaleDiscountMode,
} from "../saleItemDiscount";

export function useSaleItemEditor(
  draft: Ref<SaleFormDraft>,
  currency: Ref<SupportedCurrency>,
  api: ReturnType<typeof saleFormApi>,
  scope: Ref<SaleFormScope>,
) {
  const editingLineKey = ref("");
  const itemDraft = ref<SaleFormLine | null>(null);
  const itemLoading = ref(false);
  const itemError = ref("");
  const itemDiscountMode = ref("amount");
  let request: AbortController | undefined;
  const itemEditorOpen = computed(() => Boolean(editingLineKey.value));
  const itemValid = computed(() =>
    Boolean(
      itemDraft.value &&
      validSaleLine(itemDraft.value, currency.value) &&
      validSaleAssignments(
        itemDraft.value,
        currency.value,
        Boolean(itemDraft.value.requireSelectEmployee),
      ),
    ),
  );
  async function editItem(line: SaleFormLine) {
    request?.abort();
    editingLineKey.value = line.key;
    itemDraft.value = {
      ...line,
      modifierIds: [...line.modifierIds],
      commissions: line.commissions?.map((row) => ({ ...row })) ?? [],
    };
    if (line.discountMode !== "percent")
      itemDraft.value.discountPercent = (line.discountBps ?? 0) / 100;
    itemDiscountMode.value =
      line.discountBps != null ? "percent" : line.discountMode || "amount";
    itemError.value = "";
    itemLoading.value = false;
    if (line.product) {
      itemDraft.value.requireSelectEmployee = Boolean(
        line.product.require_select_employee,
      );
      itemDraft.value.serviceDurationMin ??= saleServiceDuration(
        line.product,
        line.portionId,
      );
      return;
    }
    if (!line.productId) return;
    const controller = new AbortController();
    request = controller;
    itemLoading.value = true;
    try {
      const result = await api.products(
        scope.value,
        "",
        controller.signal,
        line.productId,
      );
      if (!controller.signal.aborted && itemDraft.value?.key === line.key) {
        itemDraft.value.product = result.products.find(
          (product) => product.id === line.productId,
        );
        itemDraft.value.unit ||= itemDraft.value.product?.unit || "";
        if (itemDraft.value.product) {
          itemDraft.value.requireSelectEmployee = Boolean(
            itemDraft.value.product.require_select_employee,
          );
          itemDraft.value.serviceDurationMin ??= saleServiceDuration(
            itemDraft.value.product,
            itemDraft.value.portionId,
          );
        }
      }
    } catch (cause) {
      if (!controller.signal.aborted)
        itemError.value =
          cause instanceof Error
            ? cause.message
            : "Unable to load product options";
    } finally {
      if (!controller.signal.aborted) itemLoading.value = false;
    }
  }
  function closeItemEditor() {
    request?.abort();
    editingLineKey.value = "";
    itemDraft.value = null;
    itemLoading.value = false;
  }
  function applyItemEdit() {
    if (!itemValid.value || !itemDraft.value) return;
    const original = draft.value.lines.find(
      (line) => line.key === editingLineKey.value,
    );
    if (original)
      Object.assign(original, {
        ...itemDraft.value,
        modifierIds: [...itemDraft.value.modifierIds],
        commissions: itemDraft.value.commissions?.map((row) => ({ ...row })),
      });
    closeItemEditor();
  }
  function setItemFree(value: boolean) {
    const line = itemDraft.value;
    if (!line) return;
    line.isFree = value;
    if (value) {
      line.discount = 0;
      line.discountPercent = 0;
      line.discountBps = null;
      line.discountNote = "";
    } else line.freeReason = "";
  }
  function setItemDiscountPercent(value: string) {
    const line = itemDraft.value;
    if (!line) return;
    changeSaleDiscountPercent(line, value);
  }
  function setItemDiscountMode(value: string) {
    itemDiscountMode.value = value;
    if (itemDraft.value) {
      setSaleDiscountMode(itemDraft.value, value);
    }
  }
  onScopeDispose(() => request?.abort());
  return {
    itemDraft,
    itemLoading,
    itemError,
    itemEditorOpen,
    itemValid,
    itemDiscountMode,
    editItem,
    closeItemEditor,
    applyItemEdit,
    setItemFree,
    setItemDiscountPercent,
    setItemDiscountMode,
  };
}
