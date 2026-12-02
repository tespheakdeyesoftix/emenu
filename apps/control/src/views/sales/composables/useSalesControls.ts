import { computed, ref, type Ref } from "vue";
import type { DateRangeValue } from "frappe-ui";
import {
  saleColumnDefinitions,
  orderedSaleColumns,
  normalizeSaleColumns,
  moveSaleColumn,
  type SaleColumnKey,
} from "../../../utils/salesTable";
import type { SalesFilterKey, SalesFilterValues } from "../salesFilters";

export function useSalesFilterFields(model: Ref<SalesFilterValues>) {
  function textValue(field: SalesFilterKey) {
    return field === "dateRange" ? "" : model.value[field];
  }
  function updateDateRange(value: DateRangeValue) {
    model.value = { ...model.value, dateRange: value };
  }
  function updateText(
    field: Exclude<SalesFilterKey, "dateRange">,
    value: string,
  ) {
    model.value = {
      ...model.value,
      [field]: value,
      ...(field === "branchId" && value !== model.value.branchId
        ? { profileId: "" }
        : {}),
    };
  }
  return { textValue, updateDateRange, updateText };
}

export function useSalesColumnPicker(model: Ref<SaleColumnKey[]>) {
  const groups = ["sale", "people", "amounts", "dates"] as const;
  const view = ref("visibility");
  const orderedColumns = computed({
    get: () =>
      orderedSaleColumns(model.value).map((column) => ({
        ...column,
        id: column.key,
      })),
    set: (columns) => {
      model.value = normalizeSaleColumns(columns.map((column) => column.key));
    },
  });
  function toggle(key: SaleColumnKey, checked: boolean) {
    if (checked) {
      if (!model.value.includes(key)) model.value = [...model.value, key];
    } else if (model.value.length > 1)
      model.value = model.value.filter((column) => column !== key);
  }
  function move(key: SaleColumnKey, direction: -1 | 1) {
    model.value = moveSaleColumn(model.value, key, direction);
  }
  function selectAll() {
    model.value = normalizeSaleColumns([
      ...model.value,
      ...saleColumnDefinitions.map((column) => column.key),
    ]);
  }
  return { groups, view, orderedColumns, toggle, move, selectAll };
}
