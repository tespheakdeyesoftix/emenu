import { computed, type Ref } from "vue";
import {
  emptySaleLine,
  saleInputAmount,
  saleMinorAmount,
  type SaleFormDraft,
  type SaleFormLine,
  type SaleModifierGroup,
  type SaleProduct,
} from "../saleForm";
import type { SupportedCurrency } from "../../../utils/currency";
import {
  salePortionLabel,
  saleServiceDuration,
} from "../saleEmployeeAssignments";
import {
  changeSaleDiscountAmount,
  changeSaleDiscountPercent,
  setSaleDiscountMode,
} from "../saleItemDiscount";

export function useSaleItems(
  draft: Ref<SaleFormDraft>,
  currency: Ref<SupportedCurrency>,
) {
  const itemCount = computed(() =>
    draft.value.lines.reduce(
      (sum, line) => sum + (line.productId ? Number(line.quantity) || 0 : 0),
      0,
    ),
  );
  function addLine() {
    if (draft.value.lines.length < 60) draft.value.lines.push(emptySaleLine());
  }
  function removeLine(key: string) {
    draft.value.lines = draft.value.lines.filter((line) => line.key !== key);
    if (!draft.value.lines.length) addLine();
  }
  function selectPortion(line: SaleFormLine, value: string) {
    line.portionId = value;
    const portion = line.product?.portions.find(
      (portion) => portion.id === value,
    );
    line.portionName = portion ? salePortionLabel(portion) : null;
    const duration = line.product
      ? saleServiceDuration(line.product, value)
      : null;
    line.serviceDurationMin = duration;
    line.commissions?.forEach((commission) => {
      commission.durationMin = duration;
    });
    line.unit = portion?.unit || line.product?.unit || "";
    line.price = saleInputAmount(
      portion?.price_minor ?? line.product?.price_minor ?? 0,
      currency.value,
    );
    line.basePriceOverride = line.product?.is_open_product ? 0 : null;
    line.priceListId =
      portion?.price_list_id ?? line.product?.price_list_id ?? null;
    line.priceReason = "";
  }
  function selectProduct(line: SaleFormLine, product: SaleProduct | null) {
    const key = line.key;
    Object.assign(line, emptySaleLine(), { key });
    if (!product) return;
    Object.assign(line, {
      product,
      productId: product.id,
      productName: product.name,
      productCode: product.code,
      requireSelectEmployee: Boolean(product.require_select_employee),
    });
    selectPortion(line, product.portions[0]?.id ?? "");
  }
  function changePrice(line: SaleFormLine, value: string) {
    line.price = value;
    line.basePriceOverride = saleMinorAmount(value, currency.value);
  }
  function changeDiscount(line: SaleFormLine, value: string) {
    changeSaleDiscountAmount(line, value);
  }
  function changeLineDiscount(line: SaleFormLine, value: string | number) {
    if (line.discountMode === "percent") changeSaleDiscountPercent(line, value);
    else changeSaleDiscountAmount(line, value);
  }
  function toggleModifier(
    line: SaleFormLine,
    group: SaleModifierGroup,
    id: string,
    selected: boolean,
  ) {
    const remove = new Set(
      group.multiple ? [id] : group.options.map((option) => option.id),
    );
    line.modifierIds = line.modifierIds.filter((value) => !remove.has(value));
    if (selected) line.modifierIds.push(id);
  }
  return {
    itemCount,
    addLine,
    removeLine,
    selectProduct,
    selectPortion,
    changePrice,
    changeDiscount,
    changeLineDiscount,
    setLineDiscountMode: setSaleDiscountMode,
    toggleModifier,
  };
}
